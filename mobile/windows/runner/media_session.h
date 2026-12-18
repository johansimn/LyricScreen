#ifndef RUNNER_MEDIA_SESSION_H_
#define RUNNER_MEDIA_SESSION_H_

// Reads Windows' system media transport controls (the session Spotify, Apple Music, Groove,
// browsers and most players report to the volume flyout) on a worker thread.
//
// A plain C interface: the C++/WinRT side builds as its own library with C++20 and exceptions,
// while the Flutter runner keeps its standard settings.

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LsmSnapshot {
  char app[128];      // UTF-8: "Spotify", "Apple Music", "Chrome"...
  char title[512];
  char artist[512];
  char album[512];
  double duration;    // seconds, 0 when unknown
  double position;    // seconds, extrapolated to the moment of the call
  int playing;        // 1 while playing
} LsmSnapshot;

// Starts the worker thread (idempotent).
void lsm_start(void);

// Stops it and waits for it to finish.
void lsm_stop(void);

// Copies the latest reading. Returns 1 when a session has a track, 0 otherwise.
int lsm_snapshot(LsmSnapshot* out);

// Copies the current track's thumbnail (PNG or JPEG bytes). Returns the size, 0 when there is
// none; *data must be released with lsm_free.
int lsm_artwork(unsigned char** data);

void lsm_free(void* data);

// 0 = play/pause, 1 = next, 2 = previous, 3 = seek to `seconds`. Asynchronous.
void lsm_command(int command, double seconds);

#ifdef __cplusplus
}
#endif

#endif  // RUNNER_MEDIA_SESSION_H_
