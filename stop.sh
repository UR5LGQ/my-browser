cat << 'EOF' > stop.sh
#!/bin/bash
echo "Останавливаю трансляцию и браузер..."
pkill -f ffmpeg
pkill -f chrome
pkill -f websockify
pkill -f x11vnc
pkill -f fluxbox
pkill -f Xvfb
pulseaudio -k 2>/dev/null || true
sudo service nginx stop
rm -f /var/www/hls/*
echo "Все процессы остановлены, временные файлы очищены."
EOF

chmod +x stop.sh
