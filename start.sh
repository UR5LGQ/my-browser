#!/bin/bash
export DEBIAN_FRONTEND=noninteractive

# 1. Установка необходимых пакетов (включая PulseAudio для звука и Nginx)
sudo apt-get update && sudo apt-get install -y \
  xvfb fluxbox x11vnc novnc websockify \
  ffmpeg nginx pulseaudio dbus-x11

# Проверка и установка Google Chrome, если он еще не установлен
if ! command -v google-chrome &> /dev/null; then
    wget -O /tmp/chrome.deb https://google.com && \
    sudo apt-get install -y /tmp/chrome.deb && \
    rm /tmp/chrome.deb
fi

# 2. Настройка виртуального звука (PulseAudio)
pulseaudio -k 2>/dev/null || true
pulseaudio -D --exit-idle-time=-1
pactl load-module module-null-sink sink_name=VirtualSpeaker sink_properties=device.description=VirtualSpeaker
pactl set-default-sink VirtualSpeaker

# 3. Запуск виртуального экрана (640x360 - формат 360p)
export DISPLAY=:99
Xvfb :99 -screen 0 640x360x24 &
sleep 2
fluxbox &

# 4. Запуск VNC и веб-интерфейса для управления (порт 6080)
x11vnc -display :99 -forever -shared -nopw -bg
websockify --web=/usr/share/novnc/ 6080 localhost:5900 &

# 5. Настройка Nginx для раздачи потока на MAG322 (порт 8080)
sudo mkdir -p /var/www/hls
sudo chmod 777 /var/www/hls
cat << 'NGINX' | sudo tee /etc/nginx/sites-available/default
server {
    listen 8080;
    location / {
        root /var/www/hls;
        add_header Access-Control-Allow-Origin *;
        types {
            application/vnd.apple.mpegurl m3u8;
            video/mp2t ts;
        }
    }
}
NGINX
sudo service nginx restart

# 6. Запуск браузера на весь экран (с выводом звука в PulseAudio)
PULSE_SINK=VirtualSpeaker google-chrome --no-sandbox --disable-dev-shm-usage --window-size=640,360 --window-position=0,0 --start-maximized "https://google.com" &
sleep 3

# 7. Захват экрана + звука и нарезка в легкий HLS-поток 360p (350 кбит/с, 20 fps)
ffmpeg -f x11grab -video_size 640x360 -framerate 20 -i :99 \
  -f pulse -i VirtualSpeaker.monitor \
  -c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p \
  -b:v 350k -maxrate 350k -bufsize 700k -g 40 \
  -c:a aac -b:a 64k -ar 44100 \
  -f hls -hls_time 3 -hls_list_size 4 -hls_flags delete_segments \
  /var/www/hls/stream.m3u8
