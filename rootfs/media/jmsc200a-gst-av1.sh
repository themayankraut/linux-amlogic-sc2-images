# Installed as /etc/profile.d/jmsc200a-gst-av1.sh (desktop image): the same
# setting as /etc/environment.d/52-jmsc200a-gst-av1.conf for login shells and
# the desktop session (beta3: GStreamer decodes AV1 in software). Kept as is
# when GST_PLUGIN_FEATURE_RANK already sets a rank for v4l2slav1dec.
case ",${GST_PLUGIN_FEATURE_RANK:-}," in
*,v4l2slav1dec:*) ;;
*)
	GST_PLUGIN_FEATURE_RANK="${GST_PLUGIN_FEATURE_RANK:+$GST_PLUGIN_FEATURE_RANK,}v4l2slav1dec:NONE"
	export GST_PLUGIN_FEATURE_RANK
	;;
esac
