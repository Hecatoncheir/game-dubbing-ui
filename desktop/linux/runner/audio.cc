#include <flutter_linux/flutter_linux.h>
#include <gst/gst.h>

namespace {

struct Audio {
  GstElement* player;
  bool playing = false;
};

void stop(Audio* audio) {
  gst_element_set_state(audio->player, GST_STATE_NULL);
  audio->playing = false;
}

gint64 milliseconds(GstElement* player, bool duration) {
  gint64 value = 0;
  if (duration) {
    gst_element_query_duration(player, GST_FORMAT_TIME, &value);
  } else {
    gst_element_query_position(player, GST_FORMAT_TIME, &value);
  }
  return value > 0 ? value / GST_MSECOND : 0;
}

void respond(FlMethodCall* call, FlMethodResponse* response) {
  fl_method_call_respond(call, response, nullptr);
  g_object_unref(response);
}

void handle(FlMethodChannel*, FlMethodCall* call, gpointer user_data) {
  auto* audio = static_cast<Audio*>(user_data);
  const char* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (g_str_equal(method, "open")) {
    if (fl_value_get_type(args) != FL_VALUE_TYPE_STRING) {
      respond(call, FL_METHOD_RESPONSE(fl_method_error_response_new("audio", "Нужен путь к WAV", nullptr)));
      return;
    }
    stop(audio);
    gchar* uri = gst_filename_to_uri(fl_value_get_string(args), nullptr);
    if (!uri) {
      respond(call, FL_METHOD_RESPONSE(fl_method_error_response_new("audio", "Неверный путь к WAV", nullptr)));
      return;
    }
    g_object_set(audio->player, "uri", uri, nullptr);
    g_free(uri);
    gst_element_set_state(audio->player, GST_STATE_PAUSED);
  } else if (g_str_equal(method, "play")) {
    if (fl_value_get_type(args) == FL_VALUE_TYPE_INT) {
      gst_element_get_state(audio->player, nullptr, nullptr, 300 * GST_MSECOND);
      gst_element_seek_simple(audio->player, GST_FORMAT_TIME,
          static_cast<GstSeekFlags>(GST_SEEK_FLAG_FLUSH | GST_SEEK_FLAG_ACCURATE),
          fl_value_get_int(args) * GST_MSECOND);
    }
    if (gst_element_set_state(audio->player, GST_STATE_PLAYING) == GST_STATE_CHANGE_FAILURE) {
      respond(call, FL_METHOD_RESPONSE(fl_method_error_response_new("audio", "Не удалось воспроизвести WAV", nullptr)));
      return;
    }
    audio->playing = true;
  } else if (g_str_equal(method, "pause")) {
    gst_element_set_state(audio->player, GST_STATE_PAUSED);
    audio->playing = false;
  } else if (g_str_equal(method, "stop")) {
    stop(audio);
  } else if (g_str_equal(method, "status")) {
    GstBus* bus = gst_element_get_bus(audio->player);
    GstMessage* message = gst_bus_pop_filtered(
        bus, static_cast<GstMessageType>(GST_MESSAGE_EOS | GST_MESSAGE_ERROR));
    gst_object_unref(bus);
    if (message) {
      audio->playing = false;
      gst_message_unref(message);
    }
    g_autoptr(FlValue) result = fl_value_new_map();
    fl_value_set_string_take(result, "playing", fl_value_new_bool(audio->playing));
    fl_value_set_string_take(result, "duration", fl_value_new_int(milliseconds(audio->player, true)));
    fl_value_set_string_take(result, "position", fl_value_new_int(milliseconds(audio->player, false)));
    respond(call, FL_METHOD_RESPONSE(fl_method_success_response_new(result)));
    return;
  } else {
    respond(call, FL_METHOD_RESPONSE(fl_method_not_implemented_response_new()));
    return;
  }
  respond(call, FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr)));
}

}  // namespace

void register_audio(FlView* view) {
  gst_init(nullptr, nullptr);
  GstElement* player = gst_element_factory_make("playbin", nullptr);
  if (!player) return;
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "game_dubbing_studio/audio", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, handle, new Audio{player},
      [](gpointer data) {
        auto* audio = static_cast<Audio*>(data);
        stop(audio);
        gst_object_unref(audio->player);
        delete audio;
      });
}
