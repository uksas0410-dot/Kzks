import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:audioplayers/audioplayers.dart';

void main() {
  runApp(const ManoSpotifyApp());
}

class ManoSpotifyApp extends StatelessWidget {
  const ManoSpotifyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mano Spotify',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF121212),
        primaryColor: const Color(0xFF1DB954),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Color(0xFF181818),
          selectedItemColor: Colors.white,
          unselectedItemColor: Colors.grey,
        ),
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 1;
  final AudioPlayer _player = AudioPlayer();
  String? _clientId;

  List<dynamic> _tracks = [];
  bool _isLoading = false;

  Map<String, dynamic>? _currentTrack;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    _fetchClientId();
    _player.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() {
          _isPlaying = state == PlayerState.playing;
        });
      }
    });
  }

  Future<void> _fetchClientId() async {
    try {
      final homeRes = await http.get(Uri.parse('https://soundcloud.com'));
      final scriptRegex = RegExp(r'https://a-v2\.sndcdn\.com/assets/[^\s"]+\.js');
      final matches = scriptRegex.allMatches(homeRes.body).toList();
      for (final match in matches.reversed) {
        final jsRes = await http.get(Uri.parse(match.group(0)!));
        final idMatch = RegExp(r'client_id:"([a-zA-Z0-9]{32})"').firstMatch(jsRes.body);
        if (idMatch != null) {
          if (mounted) {
            setState(() {
              _clientId = idMatch.group(1);
            });
          }
          break;
        }
      }
    } catch (e) {
      debugPrint('Klaida gaunant client_id: $e');
    }
  }

  Future<void> _searchTracks(String query) async {
    if (query.trim().isEmpty || _clientId == null) return;
    setState(() => _isLoading = true);
    try {
      final url = Uri.parse(
        'https://api-v2.soundcloud.com/search/tracks?q=${Uri.encodeComponent(query)}&client_id=$_clientId&limit=20',
      );
      final res = await http.get(url);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _tracks = data['collection'] ?? [];
          });
        }
      }
    } catch (e) {
      debugPrint('Paieškos klaida: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _playTrack(Map<String, dynamic> track) async {
    if (_clientId == null) return;
    try {
      final transcodings = track['media']?['transcodings'] as List<dynamic>?;
      if (transcodings == null || transcodings.isEmpty) return;

      final progressive = transcodings.firstWhere(
        (t) => t['format']?['protocol'] == 'progressive',
        orElse: () => transcodings.first,
      );

      final streamInfoUrl = '${progressive['url']}?client_id=$_clientId';
      final streamRes = await http.get(Uri.parse(streamInfoUrl));
      if (streamRes.statusCode == 200) {
        final streamUrl = jsonDecode(streamRes.body)['url'];
        if (streamUrl != null) {
          if (mounted) {
            setState(() {
              _currentTrack = track;
            });
          }
          await _player.stop();
          await _player.play(UrlSource(streamUrl));
        }
      }
    } catch (e) {
      debugPrint('Grojimo klaida: $e');
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const Center(child: Text('Pagrindinis (greitai bus)', style: TextStyle(fontSize: 18))),
      _buildSearchPage(),
      const Center(child: Text('Tavo biblioteka', style: TextStyle(fontSize: 18))),
    ];

    return Scaffold(
      body: SafeArea(child: pages[_currentIndex]),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_currentTrack != null) _buildMiniPlayer(),
          BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) => setState(() => _currentIndex = index),
            items: const [
              BottomNavigationBarItem(icon: Icon(Icons.home_filled), label: 'Home'),
              BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Search'),
              BottomNavigationBarItem(icon: Icon(Icons.library_music), label: 'Your Library'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchPage() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Search', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(
            style: const TextStyle(color: Colors.black),
            decoration: InputDecoration(
              hintText: 'Ko norite paklausyti?',
              hintStyle: const TextStyle(color: Colors.black54),
              prefixIcon: const Icon(Icons.search, color: Colors.black),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: _searchTracks,
          ),
          const SizedBox(height: 16),
          if (_clientId == null)
            const Text('Jungiamasi prie SoundCloud...', style: TextStyle(color: Colors.grey))
          else if (_isLoading)
            const Center(child: CircularProgressIndicator(color: Color(0xFF1DB954)))
          else
            Expanded(
              child: ListView.builder(
                itemCount: _tracks.length,
                itemBuilder: (context, index) {
                  final track = _tracks[index];
                  final artwork = track['artwork_url'];
                  final title = track['title'] ?? 'Be pavadinimo';
                  final artist = track['user']?['username'] ?? 'Nežinomas atlikėjas';

                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: artwork != null
                        ? Image.network(artwork, width: 50, height: 50, fit: BoxFit.cover)
                        : Container(
                            width: 50,
                            height: 50,
                            color: Colors.grey[800],
                            child: const Icon(Icons.music_note),
                          ),
                    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(artist, style: const TextStyle(color: Colors.grey), maxLines: 1),
                    onTap: () => _playTrack(track),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMiniPlayer() {
    final title = _currentTrack?['title'] ?? '';
    final artist = _currentTrack?['user']?['username'] ?? '';
    final artwork = _currentTrack?['artwork_url'];

    return Container(
      color: const Color(0xFF282828),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          if (artwork != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(artwork, width: 42, height: 42, fit: BoxFit.cover),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 12)),
              ],
            ),
          ),
          IconButton(
            icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow, color: Colors.white),
            onPressed: () async {
              if (_isPlaying) {
                await _player.pause();
              } else {
                await _player.resume();
              }
            },
          ),
        ],
      ),
    );
  }
}
