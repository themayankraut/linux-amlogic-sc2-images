# Installed as /etc/profile.d/jmsc200a-gst-av1.sh (desktop image): the same
# setting as /etc/environment.d/52-jmsc200a-gst-av1.conf for login shells and
# the desktop session (beta3: GStreamer decodes AV1 and VP9 in software). A
# decoder that GST_PLUGIN_FEATURE_RANK already sets a rank for is left alone.
for _jmsc_dec in v4l2slav1dec v4l2slvp9dec; do
	case ",${GST_PLUGIN_FEATURE_RANK:-}," in
	*,"$_jmsc_dec":*) ;;
	*) GST_PLUGIN_FEATURE_RANK="${GST_PLUGIN_FEATURE_RANK:+$GST_PLUGIN_FEATURE_RANK,}$_jmsc_dec:NONE" ;;
	esac
done
unset _jmsc_dec
export GST_PLUGIN_FEATURE_RANK
