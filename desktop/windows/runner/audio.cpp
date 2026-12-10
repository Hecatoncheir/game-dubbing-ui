#include <windows.h>
#include <mmsystem.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>


namespace {

constexpr wchar_t kTrack[] = L"game_dubbing_wave";

bool Run(const std::wstring& command) {
  return mciSendStringW(command.c_str(), nullptr, 0, nullptr) == 0;
}

std::wstring Status(const wchar_t* item) {
  wchar_t output[64] = {};
  std::wstring command = std::wstring(L"status ") + kTrack + L" " + item;
  mciSendStringW(command.c_str(), output, 64, nullptr);
  return output;
}

std::wstring Wide(const std::string& value) {
  if (value.empty()) return {};
  const int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
      value.data(), static_cast<int>(value.size()), nullptr, 0);
  if (count == 0) return {};
  std::wstring output(count, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), output.data(), count);
  return output;
}

void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
            std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto& method = call.method_name();
  const auto* args = call.arguments();
  const std::wstring alias = kTrack;
  bool ok = true;

  if (method == "open") {
    const auto* path = args ? std::get_if<std::string>(args) : nullptr;
    Run(L"close " + alias);
    if (!path || path->find('"') != std::string::npos) {
      result->Error("audio", "Нужен путь к WAV");
      return;
    }
    ok = Run(L"open \"" + Wide(*path) + L"\" type waveaudio alias " + alias) &&
         Run(L"set " + alias + L" time format milliseconds");
  } else if (method == "play") {
    std::wstring command = L"play " + alias;
    if (args && (std::get_if<int32_t>(args) || std::get_if<int64_t>(args))) {
      const auto* value = std::get_if<int32_t>(args);
      command += L" from " + std::to_wstring(value ? *value : std::get<int64_t>(*args));
    } else if (Status(L"mode") == L"paused") {
      command = L"resume " + alias;
    }
    ok = Run(command);
  } else if (method == "pause") {
    ok = Run(L"pause " + alias);
  } else if (method == "stop") {
    Run(L"close " + alias);
  } else if (method == "status") {
    using flutter::EncodableValue;
    result->Success(EncodableValue(flutter::EncodableMap{
        {EncodableValue("playing"), EncodableValue(Status(L"mode") == L"playing")},
        {EncodableValue("duration"), EncodableValue(static_cast<int64_t>(_wtoi64(Status(L"length").c_str())))},
        {EncodableValue("position"), EncodableValue(static_cast<int64_t>(_wtoi64(Status(L"position").c_str())))},
    }));
    return;
  } else {
    result->NotImplemented();
    return;
  }

  if (ok) result->Success();
  else result->Error("audio", "Не удалось воспроизвести WAV");
}

}  // namespace

void RegisterAudio(flutter::BinaryMessenger* messenger) {
  flutter::MethodChannel<flutter::EncodableValue> channel(
      messenger, "game_dubbing_studio/audio", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(Handle);
}
