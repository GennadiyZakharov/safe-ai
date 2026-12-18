#!/bin/bash
set -e

LLAMA_CONFIG_DIR="$HOME/.config/llama/"
SYSD_USER_DIR="$HOME/.config/systemd/user/"

mkdir -p -- "$SYSD_USER_DIR"
mkdir -p -- "$LLAMA_CONFIG_DIR"

cp llama-server.service "$SYSD_USER_DIR"
cp server.env "$LLAMA_CONFIG_DIR"

systemctl --user daemon-reload

# Run manually
#set -a
#source ~/.config/llama/server.env
#set +a
#
#~/apps/llama/bin/llama-server --no-mmproj --jinja

#Start	      systemctl --user start llama-server
#Stop	        systemctl --user stop llama-server
#Restart	    systemctl --user restart llama-server
#Check status	systemctl --user status llama-server
#Follow logs	journalctl --user -u llama-server -f
#Disable	    systemctl --user disable --now llama-server
#Reset count  systemctl --user reset-failed llama-server

# Check llama status:
# curl -fsS http://127.0.0.1:8100/health

# Local web interface: http://127.0.0.1:8100