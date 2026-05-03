import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as parser;
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

void main() => runApp(const PineShareApp());

// ─── Tema ────────────────────────────────────────────────────────────────────

class PineTheme {
  static const verde = Color(0xFF00C853);
  static const verdeEscuro = Color(0xFF00701F);
  static const verdeClaro = Color(0xFFB9F6CA);
  static const fundo = Color(0xFF0D1117);
  static const superficie = Color(0xFF161B22);
  static const cartao = Color(0xFF1E2530);
  static const bordaSutil = Color(0xFF30363D);
  static const textoClaro = Color(0xFFF0F6FC);
  static const textoMedio = Color(0xFF8B949E);
  static const amarelo = Color(0xFFFFD700);
  static const laranja = Color(0xFFFF6B35);

  static ThemeData get tema => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.dark(
          primary: verde,
          secondary: verdeClaro,
          surface: superficie,
          background: fundo,
          onPrimary: Colors.black,
          onSurface: textoClaro,
        ),
        scaffoldBackgroundColor: fundo,
        appBarTheme: const AppBarTheme(
          backgroundColor: fundo,
          foregroundColor: textoClaro,
          elevation: 0,
          centerTitle: false,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: cartao,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: bordaSutil),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: bordaSutil),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: verde, width: 2),
          ),
          labelStyle: const TextStyle(color: textoMedio),
          hintStyle: const TextStyle(color: textoMedio),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: verde,
            foregroundColor: Colors.black,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            textStyle: const TextStyle(
                fontWeight: FontWeight.w700, letterSpacing: 0.5),
          ),
        ),
        cardTheme: CardThemeData(
          color: cartao,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: bordaSutil),
          ),
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: cartao,
          contentTextStyle: TextStyle(color: textoClaro),
          behavior: SnackBarBehavior.floating,
        ),
      );
}

// ─── App ─────────────────────────────────────────────────────────────────────

class PineShareApp extends StatelessWidget {
  const PineShareApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Pine Share',
        theme: PineTheme.tema,
        home: const HomePage(),
        debugShowCheckedModeBanner: false,
      );
}

// ─── Modelo de produto ────────────────────────────────────────────────────────

class ProdutoInfo {
  final String titulo;
  final String preco;
  final String? imagemUrl;
  final String? loja;

  const ProdutoInfo({
    required this.titulo,
    required this.preco,
    this.imagemUrl,
    this.loja,
  });
}

// ─── Serviço de scraping ─────────────────────────────────────────────────────

class ScrapingService {
  /// Tenta extrair ASIN da URL da Amazon
  static String? _extrairAsin(String url) {
    final patterns = [
      RegExp(r'/dp/([A-Z0-9]{10})'),
      RegExp(r'/gp/product/([A-Z0-9]{10})'),
      RegExp(r'asin=([A-Z0-9]{10})'),
    ];
    for (final re in patterns) {
      final m = re.firstMatch(url);
      if (m != null) return m.group(1);
    }
    return null;
  }

  static Future<ProdutoInfo> analisar(String urlOriginal) async {
    // Se for Amazon, monta URL canônica pelo ASIN para evitar redirects
    String urlFinal = urlOriginal.trim();
    final asin = _extrairAsin(urlFinal);
    if (asin != null) {
      urlFinal = 'https://www.amazon.com.br/dp/$asin';
    }

    // Detecta loja da URL original (antes de qualquer transformação)
    final uriOriginal = Uri.parse(urlOriginal.trim());
    final lojaDetectada = _nomeLoja(uriOriginal.host.replaceFirst('www.', ''));

    final uri = Uri.parse(urlFinal);
    final client = http.Client();
    late http.Response response;

    try {
      response = await client.get(uri, headers: _headers());
      // Segue redirect manual para preservar headers
      if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
        final location = response.headers['location'];
        if (location != null) {
          final redirectUri = location.startsWith('http')
              ? Uri.parse(location)
              : Uri.parse('https://www.amazon.com.br$location');
          response = await client.get(redirectUri, headers: _headers());
        }
      }
    } finally {
      client.close();
    }

    if (response.statusCode != 200) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final html = response.body;

    // Detecta página de CAPTCHA da Amazon
    if (html.contains('api-services-support@amazon.com') ||
        html.contains('Type the characters you see') ||
        html.contains('Enter the characters you see below')) {
      throw Exception('Bloqueado pela Amazon. Abra o link no navegador primeiro, depois cole aqui.');
    }

    final doc = parser.parse(html);

    // ── Título ──────────────────────────────────────────────────────────────
    String titulo =
        doc.querySelector('#productTitle')?.text.trim() ??
        doc.querySelector('#title')?.text.trim() ??
        doc.querySelector('h1.a-size-large')?.text.trim() ??
        doc.querySelector('meta[property="og:title"]')?.attributes['content']?.trim() ??
        doc.querySelector('[itemprop="name"]')?.text.trim() ??
        doc.getElementsByTagName('title').firstOrNull?.text.trim() ??
        'Produto';

    // ── Imagem ───────────────────────────────────────────────────────────────
    String? imagemUrl =
        doc.querySelector('#landingImage')?.attributes['src'] ??
        doc.querySelector('#imgTagWrapperId img')?.attributes['src'] ??
        doc.querySelector('#main-image')?.attributes['src'] ??
        doc.querySelector('meta[property="og:image"]')?.attributes['content'] ??
        doc.querySelector('[itemprop="image"]')?.attributes['src'];

    // Fallback: data-old-hires ou primeira URL em data-a-dynamic-image
    if (imagemUrl == null || imagemUrl.isEmpty) {
      final imgEl = doc.querySelector('#landingImage, .a-dynamic-image');
      imagemUrl = imgEl?.attributes['data-old-hires'] ??
          _primeiraUrlJson(imgEl?.attributes['data-a-dynamic-image']);
    }

    // ── Preço ────────────────────────────────────────────────────────────────
    String preco =
        doc.querySelector('.a-price .a-offscreen')?.text.trim() ??
        doc.querySelector('#priceblock_ourprice')?.text.trim() ??
        doc.querySelector('#priceblock_dealprice')?.text.trim() ??
        doc.querySelector('.a-color-price')?.text.trim() ??
        doc.querySelector('[itemprop="price"]')?.attributes['content'] ??
        doc.querySelector('meta[property="product:price:amount"]')?.attributes['content'] ??
        'Ver no site';

    // ── Loja via domínio ─────────────────────────────────────────────────────
    String? loja;
    try {
      final host = uri.host.replaceFirst('www.', '');
      final partes = host.split('.');
      loja = partes.length >= 2 ? _capitalized(partes[partes.length - 2]) : null;
    } catch (_) {}

    return ProdutoInfo(
      titulo: titulo.length > 120 ? '${titulo.substring(0, 120)}…' : titulo,
      preco: preco,
      imagemUrl: imagemUrl,
      loja: loja,
    );
  }

  static Map<String, String> _headers() => {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.6099.144 Mobile Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'pt-BR,pt;q=0.9',
    'Accept-Encoding': 'gzip, deflate, br',
    'Cache-Control': 'no-cache',
    'Pragma': 'no-cache',
    'Upgrade-Insecure-Requests': '1',
    'Sec-Fetch-Dest': 'document',
    'Sec-Fetch-Mode': 'navigate',
    'Sec-Fetch-Site': 'none',
  };

  /// Extrai a primeira URL de um JSON tipo {"https://...": [w,h], ...}
  static String? _primeiraUrlJson(String? json) {
    if (json == null) return null;
    final match = RegExp(r'"(https?://[^"]+)"').firstMatch(json);
    return match?.group(1);
  }

  static String _capitalized(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  /// Mapeia host para nome amigável da loja
  static String? _nomeLoja(String host) {
    const mapa = {
      'amzn.to': 'Amazon',
      'amazon.com.br': 'Amazon',
      'amazon.com': 'Amazon',
      'mercadolivre.com.br': 'Mercado Livre',
      'mercadolivre.com': 'Mercado Livre',
      'shopee.com.br': 'Shopee',
      'shopee.com': 'Shopee',
      'magazineluiza.com.br': 'Magazine Luiza',
      'magalu.com': 'Magazine Luiza',
      'americanas.com.br': 'Americanas',
      'submarino.com.br': 'Submarino',
      'casasbahia.com.br': 'Casas Bahia',
      'extra.com.br': 'Extra',
      'pontofrio.com': 'Ponto Frio',
      'kabum.com.br': 'KaBuM',
      'terabyteshop.com.br': 'Terabyte',
      'aliexpress.com': 'AliExpress',
      'ali.ski': 'AliExpress',
      's.click.aliexpress.com': 'AliExpress',
      'shein.com.br': 'Shein',
      'zattini.com.br': 'Zattini',
      'netshoes.com.br': 'Netshoes',
      'centauro.com.br': 'Centauro',
      'leroy.com.br': 'Leroy Merlin',
      'leroymerlin.com.br': 'Leroy Merlin',
      'ikea.com': 'IKEA',
      'carrefour.com.br': 'Carrefour',
    };
    // Busca exata
    if (mapa.containsKey(host)) return mapa[host];
    // Busca por sufixo (ex: loja.amazon.com.br)
    for (final entry in mapa.entries) {
      if (host.endsWith(entry.key)) return entry.value;
    }
    // Fallback: segundo-a-último segmento capitalizado
    final partes = host.split('.');
    if (partes.length >= 2) return _capitalized(partes[partes.length - 2]);
    return null;
  }
}

// ─── Tela principal ───────────────────────────────────────────────────────────

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  final _linkCtrl = TextEditingController();
  final _cupomCtrl = TextEditingController();
  final _condicaoCtrl = TextEditingController();
  final _textoExtraCtrl = TextEditingController();

  bool _carregando = false;
  bool _compartilhando = false;
  ProdutoInfo? _produto;
  String? _erro;

  late final AnimationController _animCtrl;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _linkCtrl.dispose();
    _cupomCtrl.dispose();
    _condicaoCtrl.dispose();
    _textoExtraCtrl.dispose();
    super.dispose();
  }

  Future<void> _analisarLink() async {
    final url = _linkCtrl.text.trim();
    if (url.isEmpty) return;
    if (!url.startsWith('http')) {
      _mostrarErro('URL inválida. Comece com http:// ou https://');
      return;
    }

    setState(() {
      _carregando = true;
      _erro = null;
      _produto = null;
    });
    _animCtrl.reset();

    try {
      final info = await ScrapingService.analisar(url);
      setState(() => _produto = info);
      _animCtrl.forward();
    } catch (e) {
      _mostrarErro('Não foi possível carregar o produto. Tente novamente.');
    } finally {
      setState(() => _carregando = false);
    }
  }

  void _mostrarErro(String msg) {
    setState(() => _erro = msg);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(children: [
          const Icon(Icons.error_outline, color: PineTheme.laranja, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(msg)),
        ]),
      ),
    );
  }

  String _montarTexto() {
    final p = _produto!;
    final buf = StringBuffer();
    buf.writeln('🔥 *OFERTA IMPERDÍVEL* 🔥');
    buf.writeln();
    buf.writeln('📦 ${p.titulo}');
    if (p.loja != null) buf.writeln('🏪 ${p.loja}');
    buf.writeln('💰 *${p.preco}*');
    if (_condicaoCtrl.text.isNotEmpty) {
      buf.writeln('💳 ${_condicaoCtrl.text}');
    }
    if (_cupomCtrl.text.isNotEmpty) {
      buf.writeln('🎟️ Cupom: *${_cupomCtrl.text.toUpperCase()}*');
    }
    if (_textoExtraCtrl.text.isNotEmpty) {
      buf.writeln();
      buf.writeln(_textoExtraCtrl.text);
    }
    buf.writeln();
    buf.writeln('🔗 ${_linkCtrl.text.trim()}');
    return buf.toString().trim();
  }

  Future<void> _copiarTexto() async {
    if (_produto == null) return;
    await Clipboard.setData(ClipboardData(text: _montarTexto()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('✅ Texto copiado!'),
      duration: Duration(seconds: 2),
    ));
  }

  Future<void> _compartilhar() async {
    if (_produto == null) return;
    setState(() => _compartilhando = true);

    final texto = _montarTexto();

    try {
      final imgUrl = _produto!.imagemUrl;
      if (imgUrl != null && imgUrl.startsWith('http')) {
        // Baixa imagem com headers (Amazon bloqueia requisições sem User-Agent)
        final resp = await http
            .get(Uri.parse(imgUrl), headers: {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0.6099.144 Mobile Safari/537.36',
              'Referer': 'https://www.amazon.com.br/',
              'Accept': 'image/webp,image/apng,image/*,*/*;q=0.8',
            })
            .timeout(const Duration(seconds: 15));
        if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
          final dir = await getTemporaryDirectory();
          // Usa join do dart:io via Directory para evitar conflito com alias 'p'
          final filePath = '${dir.path}/pine_oferta.jpg';
          final file = File(filePath);
          await file.writeAsBytes(resp.bodyBytes);
          await Share.shareXFiles(
            [XFile(filePath, mimeType: 'image/jpeg')],
            text: texto,
          );
        } else {
          // Imagem indisponível: compartilha só texto
          await Share.share(texto);
        }
      } else {
        await Share.share(texto);
      }
    } catch (e) {
      // Qualquer falha na imagem: compartilha texto puro
      await Share.share(texto);
    } finally {
      if (mounted) setState(() => _compartilhando = false);
    }
  }

  void _limpar() {
    setState(() {
      _produto = null;
      _erro = null;
      _linkCtrl.clear();
      _cupomCtrl.clear();
      _condicaoCtrl.clear();
      _textoExtraCtrl.clear();
    });
    _animCtrl.reset();
  }

  // ── UI ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 24),
              _buildInputSection(),
              const SizedBox(height: 16),
              _buildAnalisarButton(),
              if (_erro != null) ...[
                const SizedBox(height: 12),
                _buildErro(),
              ],
              if (_produto != null) ...[
                const SizedBox(height: 24),
                FadeTransition(
                  opacity: _fadeAnim,
                  child: _buildProdutoCard(),
                ),
              ],
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() => AppBar(
        title: Row(children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: PineTheme.verde.withOpacity(0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.bolt, color: PineTheme.verde, size: 20),
          ),
          const SizedBox(width: 10),
          const Text(
            'Pine Share',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 20,
              letterSpacing: -0.5,
              color: PineTheme.textoClaro,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: PineTheme.verde,
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              'V2 PRO',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: Colors.black,
                letterSpacing: 1,
              ),
            ),
          ),
        ]),
        actions: [
          if (_produto != null)
            IconButton(
              onPressed: _limpar,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Limpar',
              color: PineTheme.textoMedio,
            ),
        ],
      );

  Widget _buildHeader() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              PineTheme.verde.withOpacity(0.12),
              PineTheme.verdeEscuro.withOpacity(0.05),
            ],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: PineTheme.verde.withOpacity(0.25)),
        ),
        child: Row(children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Compartilhe ofertas em segundos',
                  style: TextStyle(
                    color: PineTheme.textoClaro,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Cole o link, edite e dispare no WhatsApp, Telegram e mais.',
                  style: TextStyle(
                    color: PineTheme.textoMedio,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Icon(Icons.rocket_launch_rounded,
              size: 36, color: PineTheme.verde.withOpacity(0.7)),
        ]),
      );

  Widget _buildInputSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Link do produto'),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _linkCtrl,
                keyboardType: TextInputType.url,
                style: const TextStyle(
                    color: PineTheme.textoClaro, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'https://...',
                  prefixIcon: const Icon(Icons.link_rounded,
                      color: PineTheme.textoMedio, size: 20),
                  suffixIcon: _linkCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded,
                              color: PineTheme.textoMedio, size: 18),
                          onPressed: () =>
                              setState(() => _linkCtrl.clear()),
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _analisarLink(),
              ),
            ),
          ]),
        ],
      );

  Widget _buildAnalisarButton() => SizedBox(
        height: 52,
        child: ElevatedButton.icon(
          onPressed: _carregando ? null : _analisarLink,
          icon: _carregando
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.black,
                  ),
                )
              : const Icon(Icons.search_rounded, size: 20),
          label: Text(_carregando ? 'Analisando…' : 'Analisar Produto'),
          style: ElevatedButton.styleFrom(
            backgroundColor:
                _carregando ? PineTheme.bordaSutil : PineTheme.verde,
          ),
        ),
      );

  Widget _buildErro() => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: PineTheme.laranja.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border:
              Border.all(color: PineTheme.laranja.withOpacity(0.4)),
        ),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded,
              color: PineTheme.laranja, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _erro!,
              style: const TextStyle(
                  color: PineTheme.laranja, fontSize: 13),
            ),
          ),
        ]),
      );

  Widget _buildProdutoCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Cabeçalho do card
              Row(children: [
                Container(
                  width: 6,
                  height: 24,
                  decoration: BoxDecoration(
                    color: PineTheme.verde,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Produto encontrado',
                  style: TextStyle(
                    color: PineTheme.verde,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    letterSpacing: 0.3,
                  ),
                ),
                const Spacer(),
                if (_produto!.loja != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: PineTheme.bordaSutil,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _produto!.loja!,
                      style: const TextStyle(
                        color: PineTheme.textoMedio,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 16),

              // Imagem + info
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_produto!.imagemUrl != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        _produto!.imagemUrl!,
                        width: 90,
                        height: 90,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            _imagemPlaceholder(),
                      ),
                    )
                  else
                    _imagemPlaceholder(),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _produto!.titulo,
                          style: const TextStyle(
                            color: PineTheme.textoClaro,
                            fontSize: 13,
                            height: 1.4,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _produto!.preco,
                          style: const TextStyle(
                            color: PineTheme.verde,
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Divider(color: PineTheme.bordaSutil),
              const SizedBox(height: 16),

              // Campos extras
              const _Label('Condição de pagamento'),
              const SizedBox(height: 6),
              TextField(
                controller: _condicaoCtrl,
                style: const TextStyle(
                    color: PineTheme.textoClaro, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: 'Ex: 10x sem juros no cartão',
                  prefixIcon: Icon(Icons.credit_card_rounded,
                      color: PineTheme.textoMedio, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              const _Label('Cupom de desconto'),
              const SizedBox(height: 6),
              TextField(
                controller: _cupomCtrl,
                style: const TextStyle(
                    color: PineTheme.textoClaro, fontSize: 14),
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  hintText: 'Ex: PINE10',
                  prefixIcon: Icon(Icons.confirmation_number_rounded,
                      color: PineTheme.textoMedio, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              const _Label('Mensagem extra (opcional)'),
              const SizedBox(height: 6),
              TextField(
                controller: _textoExtraCtrl,
                style: const TextStyle(
                    color: PineTheme.textoClaro, fontSize: 14),
                maxLines: 2,
                decoration: const InputDecoration(
                  hintText: 'Alguma observação para o post...',
                  prefixIcon: Icon(Icons.edit_note_rounded,
                      color: PineTheme.textoMedio, size: 18),
                ),
              ),
              const SizedBox(height: 20),

              // Preview do texto
              _buildPreviewTexto(),
              const SizedBox(height: 16),

              // Botões de ação
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _copiarTexto,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copiar texto'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PineTheme.textoClaro,
                      side: const BorderSide(color: PineTheme.bordaSutil),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed:
                          _compartilhando ? null : _compartilhar,
                      icon: _compartilhando
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black),
                            )
                          : const Icon(Icons.share_rounded, size: 18),
                      label: Text(_compartilhando
                          ? 'Enviando…'
                          : 'Compartilhar'),
                    ),
                  ),
                ),
              ]),
            ],
          ),
        ),
      );

  Widget _buildPreviewTexto() => GestureDetector(
        onTap: _copiarTexto,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: PineTheme.fundo,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: PineTheme.bordaSutil.withOpacity(0.5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.preview_rounded,
                    color: PineTheme.textoMedio, size: 14),
                const SizedBox(width: 6),
                const Text(
                  'Prévia da mensagem',
                  style: TextStyle(
                    color: PineTheme.textoMedio,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
                const Spacer(),
                const Icon(Icons.touch_app_rounded,
                    color: PineTheme.textoMedio, size: 13),
              ]),
              const SizedBox(height: 10),
              AnimatedBuilder(
                animation: Listenable.merge(
                    [_cupomCtrl, _condicaoCtrl, _textoExtraCtrl]),
                builder: (_, __) => Text(
                  _montarTexto(),
                  style: const TextStyle(
                    color: PineTheme.textoClaro,
                    fontSize: 12,
                    height: 1.6,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _imagemPlaceholder() => Container(
        width: 90,
        height: 90,
        decoration: BoxDecoration(
          color: PineTheme.bordaSutil,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.image_not_supported_rounded,
            color: PineTheme.textoMedio, size: 32),
      );
}

// ─── Widget auxiliar ──────────────────────────────────────────────────────────

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          color: PineTheme.textoMedio,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.4,
        ),
      );
}