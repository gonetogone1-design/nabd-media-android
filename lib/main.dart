import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'engine_service.dart';
import 'models.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.bgBase,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const NabdMediaApp());
}

class NabdMediaApp extends StatelessWidget {
  const NabdMediaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'نبض ميديا',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final EngineService _engine = EngineService();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _subLangsCtrl = TextEditingController();
  final TextEditingController _proxyCtrl = TextEditingController();
  final TextEditingController _templateCtrl = TextEditingController();

  StreamSubscription<Map<String, dynamic>>? _eventSub;

  int _tabIndex = 0;
  bool _analyzing = false;
  bool _updatingYtDlp = false;
  String? _analyzeError;
  String? _detectedPlatform;
  MediaPreview? _preview;

  String _selectedMode = 'video';
  String _selectedQuality = '1080';
  String _selectedVideoContainer = 'mp4';
  String _selectedAudioFormat = 'mp3';
  String _selectedAudioBitrate = '320';
  bool _embedSubtitles = false;

  String _libraryFilter = 'all'; // all | video | audio
  String _libraryQuery = '';

  AppSettings _settings = AppSettings();
  EngineStatus _status = const EngineStatus();
  final List<DownloadTask> _tasks = [];
  List<HistoryItem> _history = [];

  @override
  void initState() {
    super.initState();
    _bootstrap();
    _urlCtrl.addListener(_onUrlChanged);
    _searchCtrl.addListener(() {
      setState(() => _libraryQuery = _searchCtrl.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _urlCtrl.dispose();
    _searchCtrl.dispose();
    _subLangsCtrl.dispose();
    _proxyCtrl.dispose();
    _templateCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final (settings, history) = await _engine.loadState();
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _history = history;
      _syncSettingsControllers();
    });

    _eventSub = _engine.events.listen(_handleEngineEvent);

    // Check if opened via Android Share sheet (ACTION_SEND).
    final shared = await _engine.getInitialSharedUrl();
    if (shared != null && shared.isNotEmpty && mounted) {
      _applyIncomingUrl(shared);
    }

    await _refreshStatus();
  }

  void _syncSettingsControllers() {
    _subLangsCtrl.text = _settings.subtitleLangs;
    _proxyCtrl.text = _settings.proxy;
    _templateCtrl.text = _settings.filenameTemplate;
  }

  Future<void> _refreshStatus() async {
    final st = await _engine.getStatus();
    if (!mounted) return;
    setState(() => _status = st);
  }

  Future<void> _persist() async {
    await _engine.saveState(_settings, _history);
  }

  void _onUrlChanged() {
    final label = detectPlatformLabel(_urlCtrl.text);
    if (label != _detectedPlatform) {
      setState(() => _detectedPlatform = label);
    }
    if (_analyzeError != null && _urlCtrl.text.isEmpty) {
      setState(() => _analyzeError = null);
    }
  }

  void _applyIncomingUrl(String url) {
    setState(() {
      _tabIndex = 0;
      _urlCtrl.text = url;
      _analyzeError = null;
    });
    _showSnack('تم استقبال الرابط تلقائياً');
    _analyzeUrl();
  }

  void _handleEngineEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type'] as String?;
    if (type == 'shared_url') {
      final url = event['url'] as String?;
      if (url != null && url.isNotEmpty) _applyIncomingUrl(url);
      return;
    }

    if (type == 'task_update') {
      final id = event['id'] as String?;
      if (id == null) return;
      final idx = _tasks.indexWhere((t) => t.id == id);
      if (idx == -1) return;
      setState(() {
        final task = _tasks[idx];
        task.status = (event['status'] as String?) ?? task.status;
        task.progress = (event['progress'] as num?)?.toDouble() ?? task.progress;
        task.eta = (event['eta'] as num?)?.toInt() ?? task.eta;
        task.line = (event['line'] as String?) ?? task.line;
        if (event['uri'] is String) task.uri = event['uri'] as String;
        if (event['filename'] is String) task.filename = event['filename'] as String;
        if (event['totalBytes'] is num) {
          task.totalBytes = (event['totalBytes'] as num).toInt();
        }
      });
      if (event['status'] == 'completed') {
        _refreshStatus();
      }
      return;
    }

    if (type == 'history_added') {
      final raw = event['item'];
      if (raw is Map) {
        final item = HistoryItem.fromMap(raw);
        setState(() {
          _history.insert(0, item);
          if (_history.length > 200) _history = _history.sublist(0, 200);
        });
        _persist();
        _showSnack(
          'اكتمل تنزيل: ${item.title}',
          actionLabel: 'المكتبة',
          onAction: () => setState(() => _tabIndex = 2),
        );
      }
    }
  }

  void _showSnack(
    String message, {
    bool isError = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? AppColors.onErrorContainer : AppColors.onSurface,
          ),
        ),
        backgroundColor: isError
            ? const Color(0xEC321717)
            : const Color(0xEC18252F),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 94),
        action: actionLabel != null && onAction != null
            ? SnackBarAction(
                label: actionLabel,
                textColor: AppColors.primary,
                onPressed: onAction,
              )
            : null,
      ),
    );
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _showSnack('الحافظة فارغة', isError: true);
      return;
    }
    setState(() {
      _urlCtrl.text = text;
      _analyzeError = null;
    });
    _showSnack('تم لصق الرابط');
  }

  Future<void> _analyzeUrl() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _analyzeError = 'يرجى لصق رابط الفيديو أو الصوت أولاً.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _analyzing = true;
      _analyzeError = null;
      _preview = null;
    });

    try {
      final info = await _engine.analyzeUrl(url, proxy: _settings.proxy);
      if (!mounted) return;
      final defaultQ = _settings.defaultQuality;
      String pickedQ = info.qualities.isNotEmpty
          ? '${info.qualities.first.height}'
          : '1080';
      if (defaultQ != 'best' &&
          info.qualities.any((q) => '${q.height}' == defaultQ)) {
        pickedQ = defaultQ;
      }
      setState(() {
        _preview = info;
        _selectedMode = _settings.defaultMode;
        _selectedQuality = pickedQ;
        _selectedVideoContainer = _settings.videoContainer;
        _selectedAudioFormat = _settings.audioFormat;
        _selectedAudioBitrate = _settings.audioBitrate;
        _embedSubtitles = _settings.embedSubtitles;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _analyzeError = e.message ?? 'تعذّر تحليل الرابط.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _analyzeError = 'تعذّر تحليل الرابط: $e');
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _startDownload() async {
    final info = _preview;
    if (info == null) return;
    final rand = Random.secure();
    final id = List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join();
    final container = _selectedMode == 'audio'
        ? _selectedAudioFormat
        : _selectedVideoContainer;

    final task = DownloadTask(
      id: id,
      url: info.url,
      title: info.title,
      uploader: info.uploader,
      thumbnail: info.thumbnail,
      platform: info.platform,
      duration: info.duration,
      mode: _selectedMode,
      quality: _selectedQuality,
      container: container,
      audioBitrate: _selectedAudioBitrate,
      embedSubtitles: _embedSubtitles,
      isPlaylist: info.isPlaylist,
      status: 'queued',
      progress: 0.0,
      line: 'جاري البدء...',
    );

    setState(() => _tasks.insert(0, task));

    try {
      await _engine.startDownload({
        'id': id,
        'url': info.url,
        'title': info.title,
        'uploader': info.uploader,
        'thumbnail': info.thumbnail,
        'platform': info.platform,
        'duration': info.duration,
        'mode': _selectedMode,
        'quality': _selectedQuality,
        'container': container,
        'audioBitrate': _selectedAudioBitrate,
        'embedMetadata': _settings.embedMetadata,
        'embedThumbnail': _settings.embedThumbnail,
        'embedSubtitles': _embedSubtitles,
        'subtitleLangs': _settings.subtitleLangs,
        'isPlaylist': info.isPlaylist,
        'proxy': _settings.proxy,
        'filenameTemplate': _settings.filenameTemplate,
      });
      _showSnack(
        'تم بدء التنزيل في القائمة',
        actionLabel: 'التنزيلات',
        onAction: () => setState(() => _tabIndex = 1),
      );
    } catch (e) {
      setState(() {
        task.status = 'error';
        task.line = 'تعذّر بدء التنزيل: $e';
      });
    }
  }

  Future<void> _retryTask(DownloadTask old) async {
    final rand = Random.secure();
    final id = List.generate(12, (_) => rand.nextInt(16).toRadixString(16)).join();
    final task = DownloadTask(
      id: id,
      url: old.url,
      title: old.title,
      uploader: old.uploader,
      thumbnail: old.thumbnail,
      platform: old.platform,
      duration: old.duration,
      mode: old.mode,
      quality: old.quality,
      container: old.container,
      audioBitrate: old.audioBitrate,
      embedSubtitles: old.embedSubtitles,
      isPlaylist: old.isPlaylist,
      status: 'queued',
      line: 'إعادة المحاولة...',
    );
    setState(() => _tasks.insert(0, task));
    await _engine.startDownload({
      'id': id,
      'url': old.url,
      'title': old.title,
      'uploader': old.uploader,
      'thumbnail': old.thumbnail,
      'platform': old.platform,
      'duration': old.duration,
      'mode': old.mode,
      'quality': old.quality,
      'container': old.container,
      'audioBitrate': old.audioBitrate,
      'embedMetadata': _settings.embedMetadata,
      'embedThumbnail': _settings.embedThumbnail,
      'embedSubtitles': old.embedSubtitles,
      'subtitleLangs': _settings.subtitleLangs,
      'isPlaylist': old.isPlaylist,
      'proxy': _settings.proxy,
      'filenameTemplate': _settings.filenameTemplate,
    });
  }

  Future<void> _saveSettings() async {
    _settings.subtitleLangs = _subLangsCtrl.text.trim().isEmpty
        ? 'ar,en'
        : _subLangsCtrl.text.trim();
    _settings.proxy = _proxyCtrl.text.trim();
    _settings.filenameTemplate = _templateCtrl.text.trim().isEmpty
        ? '%(title).100B [%(id)s].%(ext)s'
        : _templateCtrl.text.trim();
    await _persist();
    _showSnack('تم حفظ الإعدادات بنجاح');
  }

  Future<void> _updateYtDlp() async {
    setState(() => _updatingYtDlp = true);
    final res = await _engine.updateYtDlp();
    if (!mounted) return;
    setState(() => _updatingYtDlp = false);
    _showSnack(
      (res['message'] as String?) ?? 'انتهى التحقق',
      isError: res['ok'] != true,
    );
    await _refreshStatus();
  }

  Future<void> _confirmDeleteHistory(HistoryItem item) async {
    bool deleteFromDisk = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('حذف من المكتبة'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'هل تريد حذف "${item.title}"؟',
                  style: const TextStyle(color: AppColors.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  value: deleteFromDisk,
                  onChanged: (v) => setLocal(() => deleteFromDisk = v ?? true),
                  contentPadding: EdgeInsets.zero,
                  activeColor: AppColors.primary,
                  checkColor: AppColors.onPrimary,
                  title: const Text('حذف الملف من الهاتف أيضاً', style: TextStyle(fontSize: 13.5)),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: const Color(0xFF2F0908),
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('حذف'),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true) {
      if (deleteFromDisk && item.uri.isNotEmpty) {
        await _engine.deleteFile(item.uri);
      }
      setState(() => _history.removeWhere((x) => x.id == item.id));
      await _persist();
      await _refreshStatus();
      _showSnack('تم الحذف');
    }
  }

  int get _activeTasksCount => _tasks.where((t) => t.isActive).length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      backgroundColor: AppColors.bgBase,
      body: AmbientBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildTopBar(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeIn,
                  child: switch (_tabIndex) {
                    0 => _buildHomeTab(),
                    1 => _buildDownloadsTab(),
                    2 => _buildLibraryTab(),
                    _ => _buildSettingsTab(),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: GlassBottomNav(
        currentIndex: _tabIndex,
        activeDownloadsCount: _activeTasksCount,
        onTap: (i) {
          setState(() => _tabIndex = i);
          if (i == 3) _refreshStatus();
        },
      ),
    );
  }

  Widget _buildTopBar() {
    final busy = _activeTasksCount > 0;
    final pillText = busy
        ? '$_activeTasksCount نشط'
        : (_status.ytDlpReady ? 'yt-dlp ${_status.ytDlpVersion}' : 'جاري التهيئة');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xCC0C151B),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: AppColors.glassBorderStrong),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF1F3844), Color(0xFF0C171F)],
                    ),
                    border: Border.all(color: AppColors.glassBorderStrong),
                  ),
                  child: const Icon(
                    Icons.arrow_downward_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 11),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'نبض ميديا',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.onSurface,
                        ),
                      ),
                      Text(
                        'محرك yt-dlp مدمج على جهازك',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    setState(() => _tabIndex = 3);
                    _refreshStatus();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0x10FFFFFF),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppColors.glassBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: busy
                                ? AppColors.primary
                                : (_status.ytDlpReady
                                    ? AppColors.secondary
                                    : AppColors.tertiary),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            pillText,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== HOME TAB ====================
  Widget _buildHomeTab() {
    const platforms = [
      'YouTube', 'TikTok', 'Instagram', 'X / Twitter', 'Facebook',
      'Reddit', 'SoundCloud', 'Twitch', 'Vimeo', 'Pinterest', 'Telegram',
    ];

    return ListView(
      key: const ValueKey('tab_home'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 118),
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'احفظ أي فيديو أو صوت بسهولة',
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onSurface,
                  height: 1.3,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'الصق الرابط أو شاركه مباشرةً من يوتيوب وتيك توك وإنستغرام وأكثر من ألف منصة أخرى.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppColors.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // URL Input Card
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.glassInput,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Row(
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        Icons.link_rounded,
                        color: AppColors.onSurfaceVariant,
                        size: 21,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _urlCtrl,
                        textDirection: TextDirection.ltr,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _analyzeUrl(),
                        style: const TextStyle(
                          color: AppColors.onSurface,
                          fontSize: 14,
                        ),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          hintText: 'الصق رابط الفيديو أو القائمة هنا...',
                          hintTextDirection: TextDirection.rtl,
                          hintStyle: TextStyle(
                            color: Color(0xFF6D818E),
                            fontSize: 13.5,
                          ),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                    if (_urlCtrl.text.isNotEmpty)
                      IconButton(
                        tooltip: 'مسح',
                        icon: const Icon(Icons.close_rounded, size: 19),
                        color: AppColors.onSurfaceVariant,
                        onPressed: () {
                          _urlCtrl.clear();
                          setState(() {
                            _preview = null;
                            _analyzeError = null;
                          });
                        },
                      ),
                    IconButton(
                      tooltip: 'لصق من الحافظة',
                      icon: const Icon(Icons.content_paste_rounded, size: 19),
                      color: AppColors.primary,
                      onPressed: _pasteFromClipboard,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _detectedPlatform != null
                        ? Row(
                            children: [
                              const Text(
                                'المنصة: ',
                                style: TextStyle(
                                  color: AppColors.onSurfaceVariant,
                                  fontSize: 12.5,
                                ),
                              ),
                              Flexible(
                                child: StatusBadge(
                                  label: _detectedPlatform!,
                                  bg: AppColors.primaryContainer,
                                  fg: AppColors.onPrimaryContainer,
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            'يدعم الفيديو، الصوت، الريلز، والقوائم',
                            style: TextStyle(
                              color: AppColors.onSurfaceVariant,
                              fontSize: 12.5,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _analyzing ? null : _analyzeUrl,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                      shape: const StadiumBorder(),
                    ),
                    icon: _analyzing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onPrimary,
                            ),
                          )
                        : const Icon(Icons.search_rounded, size: 18),
                    label: Text(
                      _analyzing ? 'جاري التحليل...' : 'تحليل الرابط',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              if (_analyzeError != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: AppColors.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Text(
                    _analyzeError!,
                    style: const TextStyle(
                      color: AppColors.onErrorContainer,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        // Analyzed Media Preview Card
        if (_preview != null) ...[
          const SizedBox(height: 16),
          _buildPreviewCard(_preview!),
        ],

        // Active Download Shortcut
        if (_activeTasksCount > 0) ...[
          const SizedBox(height: 16),
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            onTap: () => setState(() => _tabIndex = 1),
            child: Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _tasks.firstWhere((t) => t.isActive).title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                      Text(
                        '${_tasks.firstWhere((t) => t.isActive).progress.toStringAsFixed(0)}% · عرض قائمة التنزيلات',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_left_rounded,
                  color: AppColors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 22),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'المنصات المدعومة',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in platforms)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0x0DFFFFFF),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                '+1,000 موقع',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewCard(MediaPreview info) {
    final isAudio = _selectedMode == 'audio';
    final durText = formatDuration(info.duration);
    final viewsText = formatViews(info.viewCount);

    final ctaLabel = info.isPlaylist
        ? (isAudio
            ? 'تنزيل القائمة كصوت (${_selectedAudioFormat.toUpperCase()})'
            : 'تنزيل القائمة (${_selectedQuality}p)')
        : (isAudio
            ? 'تنزيل الصوت (${_selectedAudioFormat.toUpperCase()} · ${_selectedAudioBitrate}k)'
            : 'تنزيل الفيديو (${_selectedQuality}p · ${_selectedVideoContainer.toUpperCase()})');

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (info.thumbnail.isNotEmpty)
                    Image.network(
                      info.thumbnail,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _thumbFallback(isAudio),
                    )
                  else
                    _thumbFallback(isAudio),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xC2070E12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        info.platform,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  if (durText.isNotEmpty)
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xCC070E12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          durText,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 13),
          if (info.isPlaylist) ...[
            Align(
              alignment: Alignment.centerRight,
              child: StatusBadge(
                label: 'قائمة تشغيل · ${info.playlistCount} عنصر',
                bg: AppColors.tertiaryContainer,
                fg: AppColors.onTertiaryContainer,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            info.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.onSurface,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 10,
            children: [
              if (info.uploader.isNotEmpty)
                Text(
                  info.uploader,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              if (viewsText.isNotEmpty)
                Text(
                  viewsText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (info.isPlaylist && info.entries.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: const Color(0x66080E12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: ExpansionTile(
                title: Text(
                  'معاينة عناصر القائمة (${info.entries.length})',
                  style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
                ),
                children: [
                  for (var i = 0; i < min(info.entries.length, 15); i++)
                    ListTile(
                      dense: true,
                      title: Text(
                        '${i + 1}. ${info.entries[i].title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      trailing: info.entries[i].duration > 0
                          ? Text(
                              formatDuration(info.entries[i].duration),
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.onSurfaceVariant,
                              ),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ],
          const Divider(height: 26, color: AppColors.glassBorder),

          // Mode Segmented Control
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: AppColors.glassInput,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _modeButton('video', 'فيديو', Icons.videocam_rounded),
                    _modeButton('audio', 'صوت فقط', Icons.music_note_rounded),
                  ],
                ),
              ),
              if (!isAudio)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _embedSubtitles,
                      onChanged: (v) => setState(() => _embedSubtitles = v ?? false),
                      activeColor: AppColors.primary,
                      checkColor: AppColors.onPrimary,
                    ),
                    const Text(
                      'تضمين الترجمة',
                      style: TextStyle(fontSize: 12.5, color: AppColors.onSurfaceVariant),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 14),

          if (!isAudio) ...[
            const Text(
              'اختر الدقة',
              style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: info.qualities.map((q) {
                final val = '${q.height}';
                final selected = _selectedQuality == val;
                final sub = q.filesize > 0 ? '  ~${formatBytes(q.filesize)}' : '';
                return _selectChip(
                  label: '${q.label}$sub',
                  selected: selected,
                  onTap: () => setState(() => _selectedQuality = val),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            const Text(
              'صيغة الفيديو',
              style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: ['mp4', 'mkv', 'webm'].map((ext) {
                return _selectChip(
                  label: ext.toUpperCase(),
                  selected: _selectedVideoContainer == ext,
                  pill: true,
                  onTap: () => setState(() => _selectedVideoContainer = ext),
                );
              }).toList(),
            ),
          ] else ...[
            const Text(
              'صيغة الصوت',
              style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: ['mp3', 'm4a', 'opus', 'wav'].map((ext) {
                return _selectChip(
                  label: ext.toUpperCase(),
                  selected: _selectedAudioFormat == ext,
                  pill: true,
                  onTap: () => setState(() => _selectedAudioFormat = ext),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            const Text(
              'جودة الصوت (Bitrate)',
              style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: ['320', '256', '192', '128'].map((br) {
                return _selectChip(
                  label: '$br kbps',
                  selected: _selectedAudioBitrate == br,
                  pill: true,
                  onTap: () => setState(() => _selectedAudioBitrate = br),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _startDownload,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.download_rounded, size: 20),
            label: Text(
              ctaLabel,
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeButton(String mode, String label, IconData icon) {
    final active = _selectedMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => setState(() => _selectedMode = mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: active ? AppColors.onPrimaryContainer : AppColors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? AppColors.onPrimaryContainer : AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _selectChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool pill = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(pill ? 999 : 12),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 13, vertical: pill ? 7 : 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryContainer : const Color(0x0BFFFFFF),
          borderRadius: BorderRadius.circular(pill ? 999 : 12),
          border: Border.all(
            color: selected
                ? AppColors.primary.withValues(alpha: 0.45)
                : AppColors.glassBorder,
          ),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.onPrimaryContainer : AppColors.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumbFallback(bool isAudio) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF19303A), Color(0xFF0B161C)],
        ),
      ),
      child: Icon(
        isAudio ? Icons.music_note_rounded : Icons.videocam_rounded,
        size: 38,
        color: AppColors.primary,
      ),
    );
  }

  // ==================== DOWNLOADS TAB ====================
  Widget _buildDownloadsTab() {
    final finishedCount = _tasks.where((t) => !t.isActive).length;
    return ListView(
      key: const ValueKey('tab_downloads'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 118),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'التنزيلات',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    _activeTasksCount > 0
                        ? '$_activeTasksCount قيد التنفيذ · ${_tasks.length} إجمالي'
                        : 'تابع تقدم التنزيلات لحظة بلحظة',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (finishedCount > 0)
              TextButton(
                onPressed: () {
                  setState(() => _tasks.removeWhere((t) => !t.isActive));
                },
                child: const Text('مسح المكتمل'),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (_tasks.isEmpty)
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: const Color(0x0DFFFFFF),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.glassBorder),
                  ),
                  child: const Icon(
                    Icons.download_rounded,
                    color: AppColors.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'لا توجد تنزيلات حالياً',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'انتقل إلى الرئيسية، الصق رابطاً، وابدأ التنزيل لمتابعة التقدم هنا.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
                ),
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: () => setState(() => _tabIndex = 0),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.glassBorderStrong),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('إضافة رابط جديد'),
                ),
              ],
            ),
          )
        else
          for (final t in _tasks) ...[
            _buildTaskCard(t),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildTaskCard(DownloadTask t) {
    final (label, bg, fg, barColor) = switch (t.status) {
      'downloading' => ('جاري التحميل', AppColors.primaryContainer, AppColors.onPrimaryContainer, AppColors.primary),
      'processing' => ('جاري الدمج', AppColors.tertiaryContainer, AppColors.onTertiaryContainer, AppColors.tertiary),
      'completed' => ('مكتمل', AppColors.secondaryContainer, AppColors.onSecondaryContainer, AppColors.secondary),
      'cancelled' => ('ملغي', AppColors.errorContainer, AppColors.onErrorContainer, AppColors.error),
      'error' => ('فشل', AppColors.errorContainer, AppColors.onErrorContainer, AppColors.error),
      _ => ('في الانتظار', const Color(0x18FFFFFF), AppColors.onSurfaceVariant, AppColors.outline),
    };

    final tag = t.mode == 'audio'
        ? '${t.container.toUpperCase()} · ${t.audioBitrate}k'
        : '${t.quality}p · ${t.container.toUpperCase()}';

    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 72,
                  height: 50,
                  child: t.thumbnail.isNotEmpty
                      ? Image.network(
                          t.thumbnail,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => _thumbFallback(t.mode == 'audio'),
                        )
                      : _thumbFallback(t.mode == 'audio'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(label: label, bg: bg, fg: fg),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            tag,
                            style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (t.isActive)
                IconButton(
                  tooltip: 'إلغاء',
                  icon: const Icon(Icons.close_rounded, color: AppColors.error),
                  onPressed: () => _engine.cancelDownload(t.id),
                )
              else if (t.status == 'error' || t.status == 'cancelled')
                IconButton(
                  tooltip: 'إعادة المحاولة',
                  icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
                  onPressed: () => _retryTask(t),
                )
              else if (t.status == 'completed' && t.uri.isNotEmpty)
                IconButton(
                  tooltip: 'فتح الملف',
                  icon: const Icon(Icons.play_circle_outline_rounded, color: AppColors.secondary),
                  onPressed: () => _engine.openFile(
                    t.uri,
                    t.mode == 'audio' ? 'audio/*' : 'video/*',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (t.progress.clamp(0.0, 100.0)) / 100.0,
              minHeight: 7,
              backgroundColor: const Color(0x14FFFFFF),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '${t.progress.toStringAsFixed(1)}%',
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontSize: 11.5, color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(width: 10),
              if (t.status == 'downloading' && t.eta >= 0)
                Text(
                  'ETA ${formatEta(t.eta)}',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.onSurfaceVariant),
                )
              else if (t.status == 'completed' && t.totalBytes > 0)
                Text(
                  formatBytes(t.totalBytes),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.onSurfaceVariant),
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t.line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    fontSize: 11,
                    color: t.status == 'error'
                        ? AppColors.onErrorContainer
                        : AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== LIBRARY TAB ====================
  Widget _buildLibraryTab() {
    final filtered = _history.where((item) {
      if (_libraryFilter != 'all' && item.mode != _libraryFilter) return false;
      if (_libraryQuery.isNotEmpty) {
        final hay = '${item.title} ${item.uploader} ${item.platform} ${item.container}'.toLowerCase();
        return hay.contains(_libraryQuery);
      }
      return true;
    }).toList();

    return ListView(
      key: const ValueKey('tab_library'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 118),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'المكتبة',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    _history.isEmpty
                        ? 'جميع الملفات المحفوظة في Downloads/NabdMedia'
                        : '${_history.length} ملف محفوظ على الهاتف',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (_history.isNotEmpty)
              TextButton(
                onPressed: () async {
                  setState(() => _history.clear());
                  await _persist();
                  _showSnack('تم مسح السجل');
                },
                child: const Text(
                  'مسح السجل',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: AppColors.glassFill,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: TextField(
            controller: _searchCtrl,
            style: const TextStyle(color: AppColors.onSurface, fontSize: 14),
            decoration: const InputDecoration(
              border: InputBorder.none,
              icon: Icon(Icons.search_rounded, color: AppColors.onSurfaceVariant),
              hintText: 'ابحث في الملفات المحمّلة...',
              hintStyle: TextStyle(color: Color(0xFF6D818E), fontSize: 13.5),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            _selectChip(
              label: 'الكل',
              selected: _libraryFilter == 'all',
              pill: true,
              onTap: () => setState(() => _libraryFilter = 'all'),
            ),
            _selectChip(
              label: 'فيديو',
              selected: _libraryFilter == 'video',
              pill: true,
              onTap: () => setState(() => _libraryFilter = 'video'),
            ),
            _selectChip(
              label: 'صوت',
              selected: _libraryFilter == 'audio',
              pill: true,
              onTap: () => setState(() => _libraryFilter = 'audio'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: const Color(0x0DFFFFFF),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.glassBorder),
                  ),
                  child: const Icon(
                    Icons.folder_outlined,
                    color: AppColors.primary,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'مكتبتك فارغة بعد',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'ستظهر هنا كل المقاطع المحمّلة مع إمكانية التشغيل والمشاركة والحذف.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
                ),
              ],
            ),
          )
        else
          for (final item in filtered) ...[
            _buildHistoryCard(item),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _buildHistoryCard(HistoryItem item) {
    final isAudio = item.mode == 'audio';
    return GlassCard(
      padding: const EdgeInsets.all(12),
      onTap: () => _engine.openFile(item.uri, item.mime),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 92,
              height: 64,
              child: item.thumbnail.isNotEmpty
                  ? Image.network(
                      item.thumbnail,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _thumbFallback(isAudio),
                    )
                  : _thumbFallback(isAudio),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.3),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 7,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(
                      label: item.container.toUpperCase(),
                      bg: isAudio ? AppColors.secondaryContainer : const Color(0x16FFFFFF),
                      fg: isAudio ? AppColors.onSecondaryContainer : AppColors.onSurface,
                    ),
                    Text(
                      formatBytes(item.filesize),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.onSurfaceVariant),
                    ),
                    if (item.completedAt > 0)
                      Text(
                        formatShortDate(item.completedAt),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            children: [
              IconButton(
                tooltip: 'مشاركة',
                icon: const Icon(Icons.share_rounded, size: 19, color: AppColors.onSurfaceVariant),
                onPressed: () => _engine.shareFile(item.uri, item.mime),
              ),
              IconButton(
                tooltip: 'حذف',
                icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.error),
                onPressed: () => _confirmDeleteHistory(item),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==================== SETTINGS TAB ====================
  Widget _buildSettingsTab() {
    return ListView(
      key: const ValueKey('tab_settings'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 118),
      children: [
        const Text(
          'الإعدادات',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
        ),
        const Text(
          'تحكم في الجودة الافتراضية وحالة محرك yt-dlp المدمج',
          style: TextStyle(fontSize: 12.5, color: AppColors.onSurfaceVariant),
        ),
        const SizedBox(height: 14),

        // Engine Status Card
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'حالة المحرك والتخزين',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _statTile('yt-dlp', _status.ytDlpVersion, _status.ytDlpReady)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statTile(
                      'FFmpeg',
                      _status.ffmpegReady ? 'متوفر' : 'غير جاهز',
                      _status.ffmpegReady,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _statTile('الملفات', '${_status.downloadsCount}', true)),
                  const SizedBox(width: 8),
                  Expanded(child: _statTile('المساحة', formatBytes(_status.downloadsSize), true)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _status.downloadsPath,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.onSurfaceVariant),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _updatingYtDlp ? null : _updateYtDlp,
                    icon: _updatingYtDlp
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 17),
                    label: const Text('تحديث yt-dlp'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Preferences Card
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'التفضيلات الافتراضية',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              _dropdownRow(
                label: 'الوضع الافتراضي',
                value: _settings.defaultMode,
                items: const [
                  DropdownMenuItem(value: 'video', child: Text('فيديو')),
                  DropdownMenuItem(value: 'audio', child: Text('صوت فقط')),
                ],
                onChanged: (v) => setState(() => _settings.defaultMode = v!),
              ),
              _dropdownRow(
                label: 'دقة الفيديو الافتراضية',
                value: _settings.defaultQuality,
                items: const [
                  DropdownMenuItem(value: 'best', child: Text('Best available')),
                  DropdownMenuItem(value: '2160', child: Text('4K (2160p)')),
                  DropdownMenuItem(value: '1440', child: Text('2K (1440p)')),
                  DropdownMenuItem(value: '1080', child: Text('1080p Full HD')),
                  DropdownMenuItem(value: '720', child: Text('720p HD')),
                  DropdownMenuItem(value: '480', child: Text('480p')),
                  DropdownMenuItem(value: '360', child: Text('360p')),
                ],
                onChanged: (v) => setState(() => _settings.defaultQuality = v!),
              ),
              _dropdownRow(
                label: 'صيغة الفيديو',
                value: _settings.videoContainer,
                items: const [
                  DropdownMenuItem(value: 'mp4', child: Text('MP4')),
                  DropdownMenuItem(value: 'mkv', child: Text('MKV')),
                  DropdownMenuItem(value: 'webm', child: Text('WEBM')),
                ],
                onChanged: (v) => setState(() => _settings.videoContainer = v!),
              ),
              _dropdownRow(
                label: 'صيغة الصوت',
                value: _settings.audioFormat,
                items: const [
                  DropdownMenuItem(value: 'mp3', child: Text('MP3')),
                  DropdownMenuItem(value: 'm4a', child: Text('M4A')),
                  DropdownMenuItem(value: 'opus', child: Text('OPUS')),
                  DropdownMenuItem(value: 'wav', child: Text('WAV')),
                ],
                onChanged: (v) => setState(() => _settings.audioFormat = v!),
              ),
              _dropdownRow(
                label: 'جودة الصوت',
                value: _settings.audioBitrate,
                items: const [
                  DropdownMenuItem(value: '320', child: Text('320 kbps')),
                  DropdownMenuItem(value: '256', child: Text('256 kbps')),
                  DropdownMenuItem(value: '192', child: Text('192 kbps')),
                  DropdownMenuItem(value: '128', child: Text('128 kbps')),
                ],
                onChanged: (v) => setState(() => _settings.audioBitrate = v!),
              ),
              const SizedBox(height: 8),
              _textFieldSetting('لغات الترجمة المفضلة', _subLangsCtrl, 'ar,en'),
              const SizedBox(height: 10),
              _textFieldSetting('بروكسي (اختياري)', _proxyCtrl, 'socks5://127.0.0.1:9050'),
              const SizedBox(height: 10),
              _textFieldSetting(
                'قالب اسم الملف',
                _templateCtrl,
                '%(title).100B [%(id)s].%(ext)s',
              ),
              const Divider(height: 24, color: AppColors.glassBorder),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تضمين البيانات الوصفية', style: TextStyle(fontSize: 13.5)),
                subtitle: const Text('حفظ العنوان والقناة داخل الملف', style: TextStyle(fontSize: 11.5)),
                value: _settings.embedMetadata,
                onChanged: (v) => setState(() => _settings.embedMetadata = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تضمين الصورة المصغرة', style: TextStyle(fontSize: 13.5)),
                subtitle: const Text('إضافة الغلاف لملفات MP4/MKV/MP3/M4A', style: TextStyle(fontSize: 11.5)),
                value: _settings.embedThumbnail,
                onChanged: (v) => setState(() => _settings.embedThumbnail = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('تضمين الترجمة افتراضياً', style: TextStyle(fontSize: 13.5)),
                subtitle: const Text('دمج الترجمة المتوفرة عند تنزيل الفيديو', style: TextStyle(fontSize: 11.5)),
                value: _settings.embedSubtitles,
                onChanged: (v) => setState(() => _settings.embedSubtitles = v),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: _saveSettings,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.onPrimary,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
                  ),
                  child: const Text('حفظ الإعدادات', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Cookies Card
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ملف الكوكيز (اختياري)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'اختر ملف cookies.txt بصيغة Netscape لدعم المنشورات الخاصة أو المقيدة بالعمر.',
                style: TextStyle(fontSize: 12.5, color: AppColors.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _status.cookiesExists ? 'ملف cookies.txt مفعّل' : 'لم يتم اختيار ملف',
                      style: TextStyle(
                        fontSize: 13,
                        color: _status.cookiesExists
                            ? AppColors.secondary
                            : AppColors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () async {
                      try {
                        final ok = await _engine.pickCookiesFile();
                        if (ok) {
                          _showSnack('تم حفظ ملف الكوكيز');
                          await _refreshStatus();
                        }
                      } on PlatformException catch (e) {
                        _showSnack(e.message ?? 'تعذّر قراءة الملف', isError: true);
                      }
                    },
                    child: const Text('اختيار ملف'),
                  ),
                  if (_status.cookiesExists)
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
                      onPressed: () async {
                        await _engine.deleteCookiesFile();
                        await _refreshStatus();
                        _showSnack('تم حذف ملف الكوكيز');
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statTile(String label, String value, bool ok) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.glassInput,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ok ? AppColors.onSurface : AppColors.tertiary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: AppColors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _dropdownRow({
    required String label,
    required String value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.glassInput,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: value,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF101920),
                  items: items,
                  onChanged: onChanged,
                  style: const TextStyle(fontSize: 13, color: AppColors.onSurface),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _textFieldSetting(String label, TextEditingController ctrl, String hint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          textDirection: TextDirection.ltr,
          style: const TextStyle(fontSize: 13, color: AppColors.onSurface),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Color(0xFF6D818E), fontSize: 12.5),
            filled: true,
            fillColor: AppColors.glassInput,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.glassBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.glassBorder),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
            ),
          ),
        ),
      ],
    );
  }
}
