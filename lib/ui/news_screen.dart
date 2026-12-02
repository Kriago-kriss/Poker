import 'package:flutter/material.dart';

import '../net/account.dart';
import 'design.dart';
import 'motion.dart';
import 'widgets.dart';

class NewsItem {
  final String id;
  final String title;
  final String text;
  final int at;

  NewsItem(this.id, this.title, this.text, this.at);

  factory NewsItem.fromJson(Map<String, dynamic> j) {
    return NewsItem((j['id'] ?? '').toString(), (j['title'] ?? '').toString(), (j['text'] ?? '').toString(), jsonInt(j['at']));
  }
}

String newsDate(int ms) {
  DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
  const List<String> months = ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'];
  return '${t.day} ${months[t.month - 1]} ${t.year}';
}

Future<List<NewsItem>> fetchNews() async {
  Map<String, dynamic> r = await accountCall('news');
  return [for (Object? x in (r['news'] as List<dynamic>?) ?? const []) NewsItem.fromJson(x as Map<String, dynamic>)];
}

// Новости от администратора.
class NewsScreen extends StatefulWidget {
  final List<NewsItem>? initial;

  const NewsScreen({super.key, this.initial});

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  List<NewsItem> items = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      items = widget.initial!;
      loading = false;
      markSeen();
    }
    load();
  }

  Future<void> load() async {
    List<NewsItem> list = await fetchNews();
    if (!mounted) {
      return;
    }
    setState(() {
      items = list;
      loading = false;
    });
    markSeen();
  }

  void markSeen() {
    if (items.isEmpty) {
      return;
    }
    int latest = items.map((x) => x.at).reduce((a, b) => a > b ? a : b);
    AccountInfo? a = currentAccount.value;
    if (a == null || a.newsSeen < latest) {
      accountCall('newsSeen', {'at': latest});
    }
  }

  @override
  Widget build(BuildContext context) {
    PokerDesign d = designOf(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Новости')),
      body: ScreenBackground(
        child: SafeArea(
          child: loading && items.isEmpty
              ? Center(child: CircularProgressIndicator(color: d.accent))
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    children: [
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(30),
                          child: Text('Новостей пока нет', textAlign: TextAlign.center, style: TextStyle(color: d.textMuted, fontSize: 16)),
                        ),
                      for (int i = 0; i < items.length; i++)
                        Appear(
                          delayMs: i < 6 ? i * 60 : 360,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Panel(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(newsDate(items[i].at), style: TextStyle(color: d.textMuted, fontSize: 12, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  Text(items[i].title, style: TextStyle(color: d.text, fontSize: 20, fontWeight: FontWeight.w900)),
                                  const SizedBox(height: 8),
                                  SelectableText(items[i].text, style: TextStyle(color: d.text, fontSize: 15, height: 1.4)),
                                ],
                              ),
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
}
