# Installed as /etc/profile.d/jmsc200a-vaapi.sh (desktop image): the same
# setting as /etc/environment.d/50-jmsc200a-vaapi.conf for login shells
# (ssh, console), e.g. "mpv --hwdec=vaapi file.mkv" or vainfo.
export LIBVA_DRIVER_NAME=v4l2_request
