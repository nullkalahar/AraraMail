import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Prepara o HTML de uma mensagem para exibição segura.
///
/// - JavaScript desligado na WebView e bloqueado pela CSP.
/// - Nada é carregado da rede (imagens, CSS, fontes) até o usuário pedir: a
///   CSP só permite `data:`. Isso também barra pixels de rastreamento.
/// - Com "carregar imagens", libera imagens https, mas ainda remove as de
///   1×1 e as escondidas, típicas de rastreamento de abertura.
class MessageHtml {
  static final _remoteImg = RegExp(r'''<img[^>]+src\s*=\s*["']?\s*(https?:)?//''', caseSensitive: false);
  static final _trackerImg = RegExp(
    r'''<img[^>]*(width\s*=\s*["']?[01]["'\s>]|height\s*=\s*["']?[01]["'\s>]|display\s*:\s*none)[^>]*>''',
    caseSensitive: false,
  );

  static bool hasRemoteContent(String html) =>
      _remoteImg.hasMatch(html) || html.contains('url(http') || html.contains('url(//');

  static String build({
    required String? html,
    required String? text,
    required bool loadRemote,
    required Map<String, String> inlineImages,
  }) {
    var body = html ?? _textToHtml(text ?? '');
    inlineImages.forEach((cid, dataUri) {
      body = body.replaceAll('cid:$cid', dataUri);
    });
    if (loadRemote) body = body.replaceAll(_trackerImg, '');
    final img = loadRemote ? "img-src data: https:; style-src 'unsafe-inline' https:; font-src data: https:;"
        : "img-src data:; style-src 'unsafe-inline'; font-src data:;";
    return '''<!DOCTYPE html><html><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; $img script-src 'none'; frame-src 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<style>
html,body{margin:0;padding:0;background:#fff;color:#111;font-family:-apple-system,Roboto,sans-serif;font-size:15px;line-height:1.45;word-wrap:break-word;overflow-wrap:anywhere}
body{padding:12px}
img{max-width:100%;height:auto}
table{max-width:100%}
pre{white-space:pre-wrap;font-family:inherit;margin:0}
blockquote{margin:8px 0;padding-left:10px;border-left:3px solid #cbd5e1;color:#475569}
a{color:#2563eb}
</style></head><body>$body</body></html>''';
  }

  static String _textToHtml(String text) {
    final escaped = const HtmlEscape(HtmlEscapeMode.element).convert(text);
    final linked = escaped.replaceAllMapped(
        RegExp(r'(https?://[^\s<]+)'), (m) => '<a href="${m.group(1)}">${m.group(1)}</a>');
    return '<pre>$linked</pre>';
  }
}

class HtmlMessageView extends StatefulWidget {
  final String document;
  const HtmlMessageView({super.key, required this.document});
  @override
  State<HtmlMessageView> createState() => _HtmlMessageViewState();
}

class _HtmlMessageViewState extends State<HtmlMessageView> {
  late final WebViewController _ctl;

  @override
  void initState() {
    super.initState();
    _ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (req) {
          final uri = Uri.tryParse(req.url);
          if (uri == null || uri.scheme == 'about' || uri.scheme == 'data') {
            return NavigationDecision.navigate;
          }
          // Links abrem fora do app, no navegador do usuário.
          if (uri.scheme == 'http' || uri.scheme == 'https' || uri.scheme == 'mailto' || uri.scheme == 'tel') {
            launchUrl(uri, mode: LaunchMode.externalApplication);
          }
          return NavigationDecision.prevent;
        },
      ))
      ..loadHtmlString(widget.document);
  }

  @override
  void didUpdateWidget(HtmlMessageView old) {
    super.didUpdateWidget(old);
    if (old.document != widget.document) _ctl.loadHtmlString(widget.document);
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _ctl);
}
