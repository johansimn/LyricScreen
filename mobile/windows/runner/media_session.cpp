// System media transport controls reader for LyricScreen on Windows (the twin of the Mac's
// AppleEventPlayer). Built as its own static library: see runner/CMakeLists.txt.

#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <unknwn.h>

#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Media.Control.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "media_session.h"

namespace {

using winrt::Windows::Media::Control::GlobalSystemMediaTransportControlsSession;
using winrt::Windows::Media::Control::GlobalSystemMediaTransportControlsSessionManager;
using winrt::Windows::Media::Control::GlobalSystemMediaTransportControlsSessionPlaybackStatus;
using winrt::Windows::Storage::Streams::DataReader;
using SteadyClock = std::chrono::steady_clock;

struct Reading {
  bool has = false;
  std::string app, title, artist, album;
  double duration = 0;
  double position = 0;  // at `sampled`
  double rate = 1;
  bool playing = false;
  SteadyClock::time_point sampled{};
};

std::mutex g_mu;
std::condition_variable g_cv;
Reading g_reading;
std::vector<unsigned char> g_art;
std::string g_art_key;
std::deque<std::pair<int, double>> g_commands;
std::wstring g_followed;  // AUMID of the session we follow
std::atomic<bool> g_run{false};
std::thread g_thread;

std::string Utf8(const std::wstring& w) {
  if (w.empty()) return {};
  const int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
  std::string s(static_cast<size_t>(std::max(n, 0)), '\0');
  if (n > 0) {
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), n, nullptr, nullptr);
  }
  return s;
}

std::wstring Lower(std::wstring s) {
  std::transform(s.begin(), s.end(), s.begin(), [](wchar_t c) { return static_cast<wchar_t>(towlower(c)); });
  return s;
}

// A readable name for a session's app user model id ("Spotify.exe",
// "SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify", "AppleInc.AppleMusicWin_...!App", "chrome").
std::string AppName(const std::wstring& aumid) {
  const std::wstring id = Lower(aumid);
  if (id.find(L"spotify") != std::wstring::npos) return "Spotify";
  if (id.find(L"applemusic") != std::wstring::npos) return "Apple Music";
  if (id.find(L"itunes") != std::wstring::npos) return "iTunes";
  if (id.find(L"zunemusic") != std::wstring::npos || id.find(L"media player") != std::wstring::npos) {
    return "Media Player";
  }
  if (id.find(L"chrome") != std::wstring::npos) return "Chrome";
  if (id.find(L"msedge") != std::wstring::npos) return "Edge";
  if (id.find(L"firefox") != std::wstring::npos) return "Firefox";
  if (id.find(L"tidal") != std::wstring::npos) return "TIDAL";
  if (id.find(L"deezer") != std::wstring::npos) return "Deezer";
  if (id.find(L"amazon") != std::wstring::npos) return "Amazon Music";
  if (id.find(L"youtube") != std::wstring::npos) return "YouTube Music";
  std::wstring name = aumid;
  const size_t bang = name.find(L'!');
  if (bang != std::wstring::npos) name = name.substr(0, bang);
  const size_t slash = name.find_last_of(L"\\/");
  if (slash != std::wstring::npos) name = name.substr(slash + 1);
  const std::wstring lower = Lower(name);
  if (lower.size() > 4 && lower.compare(lower.size() - 4, 4, L".exe") == 0) name = name.substr(0, name.size() - 4);
  const size_t underscore = name.find(L'_');
  if (underscore != std::wstring::npos) name = name.substr(0, underscore);
  const size_t dot = name.find_last_of(L'.');
  if (dot != std::wstring::npos && dot + 1 < name.size()) name = name.substr(dot + 1);
  return name.empty() ? "Media" : Utf8(name);
}

double Seconds(winrt::Windows::Foundation::TimeSpan t) {
  return std::chrono::duration<double>(t).count();
}

std::vector<unsigned char> ReadThumbnail(
    const winrt::Windows::Storage::Streams::IRandomAccessStreamReference& ref) {
  std::vector<unsigned char> bytes;
  if (!ref) return bytes;
  auto stream = ref.OpenReadAsync().get();
  const uint64_t size = stream.Size();
  if (size == 0 || size > (16u << 20)) return bytes;
  DataReader reader(stream);
  const uint32_t loaded = reader.LoadAsync(static_cast<uint32_t>(size)).get();
  bytes.resize(loaded);
  if (loaded > 0) reader.ReadBytes(winrt::array_view<uint8_t>(bytes.data(), bytes.data() + loaded));
  return bytes;
}

void RunCommand(const GlobalSystemMediaTransportControlsSession& session, int command, double seconds) {
  switch (command) {
    case 0:
      session.TryTogglePlayPauseAsync().get();
      break;
    case 1:
      session.TrySkipNextAsync().get();
      break;
    case 2:
      session.TrySkipPreviousAsync().get();
      break;
    case 3:
      session.TryChangePlaybackPositionAsync(static_cast<int64_t>(seconds * 10000000.0)).get();
      break;
    default:
      break;
  }
}

void Worker() {
  winrt::init_apartment(winrt::apartment_type::multi_threaded);
  GlobalSystemMediaTransportControlsSessionManager manager{nullptr};
  while (g_run.load()) {
    try {
      if (!manager) manager = GlobalSystemMediaTransportControlsSessionManager::RequestAsync().get();

      // The playing session wins, Spotify first; otherwise stay with the one we follow.
      GlobalSystemMediaTransportControlsSession best{nullptr};
      int best_score = -1;
      std::wstring best_id;
      for (const auto& session : manager.GetSessions()) {
        const std::wstring id(session.SourceAppUserModelId());
        const bool playing = session.GetPlaybackInfo().PlaybackStatus() ==
                             GlobalSystemMediaTransportControlsSessionPlaybackStatus::Playing;
        const int score = (playing ? 4 : 0) + (id == g_followed ? 2 : 0) +
                          (Lower(id).find(L"spotify") != std::wstring::npos ? 1 : 0);
        if (score > best_score) {
          best_score = score;
          best = session;
          best_id = id;
        }
      }

      std::deque<std::pair<int, double>> commands;
      {
        std::lock_guard<std::mutex> lock(g_mu);
        commands.swap(g_commands);
      }
      if (best) {
        for (const auto& c : commands) RunCommand(best, c.first, c.second);
      }

      Reading r;
      if (best) {
        g_followed = best_id;
        const auto props = best.TryGetMediaPropertiesAsync().get();
        const auto timeline = best.GetTimelineProperties();
        const auto info = best.GetPlaybackInfo();
        r.has = props && !props.Title().empty();
        r.app = AppName(best_id);
        if (props) {
          r.title = Utf8(std::wstring(props.Title()));
          r.artist = Utf8(std::wstring(props.Artist()));
          r.album = Utf8(std::wstring(props.AlbumTitle()));
          if (r.artist.empty()) r.artist = Utf8(std::wstring(props.AlbumArtist()));
        }
        r.playing = info.PlaybackStatus() == GlobalSystemMediaTransportControlsSessionPlaybackStatus::Playing;
        if (const auto rate = info.PlaybackRate()) r.rate = rate.Value();
        r.duration = std::max(0.0, Seconds(timeline.EndTime()) - Seconds(timeline.StartTime()));
        r.position = std::max(0.0, Seconds(timeline.Position()) - Seconds(timeline.StartTime()));
        // Players update the timeline on changes only: run it forward from its last update.
        if (r.playing) {
          const auto age = std::chrono::duration<double>(winrt::clock::now() - timeline.LastUpdatedTime()).count();
          if (age > 0 && age < 6 * 3600) r.position += age * r.rate;
          if (r.duration > 0) r.position = std::min(r.position, r.duration);
        }
        r.sampled = SteadyClock::now();

        const std::string key = r.app + "|" + r.title + "|" + r.artist + "|" + r.album;
        bool need_art = false;
        {
          std::lock_guard<std::mutex> lock(g_mu);
          need_art = r.has && key != g_art_key;
        }
        if (need_art) {
          std::vector<unsigned char> art;
          try {
            art = ReadThumbnail(props.Thumbnail());
          } catch (...) {
            art.clear();
          }
          std::lock_guard<std::mutex> lock(g_mu);
          g_art = std::move(art);
          g_art_key = key;
        }
      }
      {
        std::lock_guard<std::mutex> lock(g_mu);
        g_reading = std::move(r);
      }
    } catch (...) {
      // The manager can fail while sessions come and go: ask for it again next time.
      manager = nullptr;
      std::lock_guard<std::mutex> lock(g_mu);
      g_reading = Reading{};
    }
    std::unique_lock<std::mutex> lock(g_mu);
    g_cv.wait_for(lock, std::chrono::milliseconds(200), [] { return !g_commands.empty() || !g_run.load(); });
  }
  winrt::uninit_apartment();
}

void CopyText(char* dst, size_t size, const std::string& src) {
  const size_t n = std::min(size - 1, src.size());
  std::memcpy(dst, src.data(), n);
  dst[n] = '\0';
}

}  // namespace

extern "C" {

void lsm_start(void) {
  bool expected = false;
  if (!g_run.compare_exchange_strong(expected, true)) return;
  g_thread = std::thread(Worker);
}

void lsm_stop(void) {
  if (!g_run.exchange(false)) return;
  g_cv.notify_all();
  if (g_thread.joinable()) g_thread.join();
}

int lsm_snapshot(LsmSnapshot* out) {
  if (out == nullptr) return 0;
  std::lock_guard<std::mutex> lock(g_mu);
  std::memset(out, 0, sizeof(LsmSnapshot));
  const Reading& r = g_reading;
  if (!r.has) return 0;
  CopyText(out->app, sizeof(out->app), r.app);
  CopyText(out->title, sizeof(out->title), r.title);
  CopyText(out->artist, sizeof(out->artist), r.artist);
  CopyText(out->album, sizeof(out->album), r.album);
  out->duration = r.duration;
  double position = r.position;
  if (r.playing) {
    position += std::chrono::duration<double>(SteadyClock::now() - r.sampled).count() * r.rate;
    if (r.duration > 0) position = std::min(position, r.duration);
  }
  out->position = position;
  out->playing = r.playing ? 1 : 0;
  return 1;
}

int lsm_artwork(unsigned char** data) {
  if (data == nullptr) return 0;
  *data = nullptr;
  std::lock_guard<std::mutex> lock(g_mu);
  if (g_art.empty()) return 0;
  auto* copy = static_cast<unsigned char*>(std::malloc(g_art.size()));
  if (copy == nullptr) return 0;
  std::memcpy(copy, g_art.data(), g_art.size());
  *data = copy;
  return static_cast<int>(g_art.size());
}

void lsm_free(void* data) { std::free(data); }

void lsm_command(int command, double seconds) {
  {
    std::lock_guard<std::mutex> lock(g_mu);
    g_commands.emplace_back(command, seconds);
  }
  g_cv.notify_all();
}

}  // extern "C"
