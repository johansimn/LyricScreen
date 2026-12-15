import 'package:material_ui/material_ui.dart';

import '../core/album_colors.dart';
import '../core/lrclib.dart';
import '../core/palette_fixtures.dart';
import '../core/settings.dart';
import '../state/lyric_controller.dart';
import 'album_cover.dart';
import 'color_utils.dart';

/// Search LRCLIB for timed lyrics. Tapping a result loads it into the live player.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.settings,
    required this.controller,
    this.onOpenLive,
  });

  final AppSettings settings;
  final LyricController controller;
  final VoidCallback? onOpenLive;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _query = TextEditingController();
  final List<LrclibRecord> _results = [];
  bool _loading = false;
  bool _hasSearched = false;
  String? _error;
  String? _openingKey;
  int _serial = 0;

  static const _suggestions = [
    'The Weeknd',
    'Billie Eilish',
    'Adele',
    'Daft Punk',
    'Kendrick Lamar',
    'Taylor Swift',
  ];

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _query.removeListener(_onQueryChanged);
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _search([String? value]) async {
    final query = (value ?? _query.text).trim();
    if (query.isEmpty || _loading) return;
    if (value != null) {
      _query.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    FocusScope.of(context).unfocus();
    final serial = ++_serial;
    setState(() {
      _loading = true;
      _hasSearched = true;
      _error = null;
      _results.clear();
    });
    try {
      final records = await widget.controller.searchTracks(query);
      if (!mounted || serial != _serial) return;
      setState(() {
        _loading = false;
        _results
          ..clear()
          ..addAll(records);
      });
    } catch (error) {
      if (!mounted || serial != _serial) return;
      setState(() {
        _loading = false;
        _error = _message(error);
      });
    }
  }

  String _message(Object error) {
    final text = error.toString();
    return text.startsWith('LyricsApiException: ') ? text.substring('LyricsApiException: '.length) : text;
  }

  void _open(LrclibRecord record) {
    if (_openingKey != null) return;
    final key = '${record.id}';
    setState(() {
      _openingKey = key;
      _error = null;
    });
    try {
      final lyrics = widget.controller.loadRecord(record);
      if (lyrics.isEmpty && !lyrics.isInstrumental) {
        setState(() {
          _openingKey = null;
          _error = 'This result has no usable words or timing.';
        });
        return;
      }
      setState(() => _openingKey = null);
      final timing = lyrics.isInstrumental
          ? 'instrumental'
          : lyrics.timing.name == 'word'
              ? 'word sync'
              : lyrics.isUnsynced
                  ? 'text only'
                  : 'line sync · estimated words';
      widget.onOpenLive?.call();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Loaded ${record.trackName} · $timing')));
      }
    } catch (error) {
      setState(() {
        _openingKey = null;
        _error = _message(error);
      });
    }
  }

  String _badge(LrclibRecord r) {
    if (r.instrumental) return 'Instrumental';
    if (r.timing == 2) return 'Word sync';
    if (r.timing == 1) return 'Line sync';
    return 'Text only';
  }

  String _duration(double? seconds) {
    if (seconds == null || !seconds.isFinite || seconds <= 0) return '--:--';
    final s = seconds.round();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.settings, widget.controller]),
      builder: (context, _) {
        final colors = widget.controller.colors;
        final accent = colors.highlight.color;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('Search', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
                    SizedBox(height: 2),
                    Text(
                      'Find timed lyrics on LRCLIB, then play them live',
                      style: TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('search-field'),
                        controller: _query,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _search(),
                        decoration: InputDecoration(
                          hintText: 'Song title or artist',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _query.text.isEmpty
                              ? null
                              : IconButton(
                                  key: const Key('search-clear'),
                                  tooltip: 'Clear',
                                  onPressed: () {
                                    _query.clear();
                                    setState(() {
                                      _results.clear();
                                      _hasSearched = false;
                                      _error = null;
                                    });
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                          filled: true,
                          fillColor: const Color(0xFF10151F),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(color: accent.withValues(alpha: 0.8), width: 1.5),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('search-submit'),
                      onPressed: _loading ? null : () => _search(),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(78, 50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        backgroundColor: colors.text.color,
                        foregroundColor: const Color(0xFF07090E),
                      ),
                      child: const Text('Search', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) => ActionChip(
                    key: Key('search-suggestion-$i'),
                    label: Text(_suggestions[i], style: const TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    onPressed: _loading ? null : () => _search(_suggestions[i]),
                  ),
                ),
              ),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(minHeight: 3, color: accent, backgroundColor: Colors.white12),
                  ),
                ),
              Expanded(child: _buildBody(colors)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(LyricColors colors) {
    if (_loading) return const SizedBox.shrink();
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF35171B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFF6B6B).withValues(alpha: 0.45)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.wifi_off_rounded, color: Color(0xFFFF9B9B), size: 20),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _error!,
                    key: const Key('search-error'),
                    style: const TextStyle(color: Color(0xFFFFD7D7), fontSize: 12.5, height: 1.35),
                  ),
                ),
                TextButton(
                  key: const Key('search-retry'),
                  onPressed: _loading ? null : () => _search(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (!_hasSearched && _results.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF111A2A), Color(0xFF0C1119)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lyrics_outlined, size: 30, color: colors.highlight.color),
                const SizedBox(height: 10),
                const Text('Search the free LRCLIB database', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                const Text(
                  'Find a song by title or artist. Word-timed lyrics are used exactly when available; line-timed lyrics get local word timing, and plain text stays as a readable page.',
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: Colors.white70),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.lock_open_rounded, size: 14, color: Colors.white54),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'No account or API key. Requests go directly to lrclib.net. Results are cached for offline replay.',
                        style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.5), height: 1.35),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('Try a search', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: colors.text.color)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final term in ['Blinding Lights', 'Bad Guy', 'Hello Adele', 'Get Lucky', 'HUMBLE.'])
                ActionChip(
                  key: Key('search-try-${term.toLowerCase()}'),
                  label: Text(term, style: const TextStyle(fontSize: 11.5)),
                  onPressed: _loading ? null : () => _search(term),
                ),
            ],
          ),
        ],
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.search_off_rounded, size: 38, color: Colors.white38),
              const SizedBox(height: 10),
              const Text('No lyrics found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 5),
              Text(
                'Try the song title with the artist name, or a shorter query.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.55)),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      key: const Key('search-results'),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 26),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final r = _results[i];
        final opening = _openingKey == '${r.id}';
        final short = r.timing == 2;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('search-result-${r.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: _openingKey == null ? () => _open(r) : null,
            child: Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFF10151F),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
              ),
              child: Row(
                children: [
                  AlbumCover(
                    fixture: paletteFixtures[r.id.abs() % paletteFixtures.length],
                    fallbackStyle: widget.settings.style,
                    size: 48,
                    radius: 11,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.trackName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text(
                          [r.artistName, if ((r.albumName ?? '').isNotEmpty) r.albumName!, _duration(r.duration)].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.55)),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: (short ? colors.highlight.color : Colors.white).withValues(alpha: short ? 0.16 : 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: (short ? colors.highlight.color : Colors.white).withValues(alpha: 0.3)),
                          ),
                          child: Text(
                            _badge(r),
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                              color: short ? colors.text.color : Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (opening)
                    SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: colors.highlight.color))
                  else
                    Icon(Icons.play_circle_outline_rounded, color: colors.highlight.color, size: 26),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
