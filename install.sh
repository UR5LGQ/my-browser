#!/bin/bash
export DEBIAN_FRONTEND=noninteractive

echo ">>> 1. Установка системных пакетов..."
sudo apt-get update && sudo apt-get install -y \
  wget curl xvfb fluxbox x11vnc novnc websockify \
  ffmpeg nginx pulseaudio dbus-x11 \
  libgbm1 libasound2 libnss3 libxss1 fonts-liberation

echo ">>> 2. Установка Google Chrome..."
if ! command -v google-chrome &> /dev/null; then
    wget -O /tmp/chrome.deb https://google.com && \
    sudo apt-get install -y /tmp/chrome.deb && \
    rm -f /tmp/chrome.deb
fi

echo ">>> 3. Настройка Nginx на порт 8080..."
sudo mkdir -p /var/www/hls
sudo chmod 777 /var/www/hls

cat << 'NGINX' | sudo tee /etc/nginx/sites-available/default > /dev/null
server {
    listen 8080 default_server;
    listen [::]:8080 default_server;
    location / {
        root /var/www/hls;
        add_header Access-Control-Allow-Origin *;
        add_header Cache-Control no-cache;
        types {
            application/vnd.apple.mpegurl m3u8;
            video/mp2t ts;
        }
    }
}
NGINX

sudo ufw allow 8080/tcp 2>/dev/null || true
sudo ufw allow 6080/tcp 2>/dev/null || true
sudo service nginx restart

echo ">>> 4. Создание рабочего скрипта start.sh..."
cat << 'START' > start.sh
#!/bin/bash
export DEBIAN_FRONTEND=noninteractive

# Очистка старых процессов
pkill -f ffmpeg 2>/dev/null || true
pkill -x chrome 2>/dev/null || true
pkill -f websockify 2>/dev/null || true
pkill -f x11vnc 2>/dev/null || true
pkill -f fluxbox 2>/dev/null || true
pkill -f Xvfb 2>/dev/null || true
sleep 1

# Виртуальный звук
pulseaudio -k 2>/dev/null || true
pulseaudio -D --exit-idle-time=-1
pactl load-module module-null-sink sink_name=VirtualSpeaker sink_properties=device.description=VirtualSpeaker
pactl set-default-sink VirtualSpeaker

# Виртуальный экран 640x360 (360p)
export DISPLAY=:99
Xvfb :99 -screen 0 640x360x24 &
sleep 2
fluxbox &

# VNC и веб-интерфейс (порт 6080)
x11vnc -display :99 -forever -shared -nopw -bg
websockify --web=/usr/share/novnc/ 6080 localhost:5900 &

# Очистка старых сегментов и перезапуск Nginx
rm -f /var/www/hls/*
sudo service nginx restart

# Запуск Google Chrome в режиме киоска (без рамок, плашек и с сохранением профиля)
mkdir -p "$HOME/chrome-profile"
PULSE_SINK=VirtualSpeaker google-chrome \
  --no-sandbox \
  --test-type \
  --user-data-dir="$HOME/chrome-profile" \
  --disable-dev-shm-usage \
  --use-gl=angle \
  --use-angle=swiftshader \
  --disable-smooth-scrolling \
  --no-first-run \
  --kiosk \
  --window-size=640,360 \
  --window-position=0,0 \
  "https://youtube.com" &
sleep 3

# Захват видео и звука с минимальной задержкой (сегменты по 2 сек) в фоне
nohup ffmpeg -thread_queue_size 1024 -f x11grab -draw_mouse 0 -video_size 640x360 -framerate 24 -i :99 \
  -thread_queue_size 1024 -f pulse -i VirtualSpeaker.monitor \
  -c:v libx264 -preset superfast -tune zerolatency -crf 28 -maxrate 650k -bufsize 1300k -pix_fmt yuv420p \
  -g 48 -keyint_min 48 -sc_threshold 0 \
  -c:a aac -b:a 64k -ar 44100 \
  -f hls -hls_time 2 -hls_list_size 3 -hls_flags delete_segments+independent_segments \
  /var/www/hls/stream.m3u8 > /tmp/ffmpeg.log 2>&1 &

sleep 2

# Проверка видимости порта 8080 и вывод ссылок
SERVER_IP=$(curl -s ifconfig.me || hostname -I | awk '{print $1}')
echo "=================================================="
if ss -tulpn | grep -q ":8080"; then
    echo "✅ ПОРТ 8080 ОТКРЫТ И СЛУШАЕТСЯ NGINX"
    echo "📺 Ссылка для MAG322: http://${SERVER_IP}:8080/stream.m3u8"
    echo "📱 Управление (VNC):  http://${SERVER_IP}:6080/vnc.html"
else
    echo "❌ ОШИБКА: Порт 8080 не запущен! Проверьте: sudo nginx -t"
fi
echo "=================================================="
START

chmod +x start.sh
./start.sh
