import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as parser;
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

void main() => runApp(const PineShareApp());

class PineShareApp extends StatelessWidget {
  const PineShareApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData(primarySwatch: Colors.green, useMaterial3: true),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _linkController = TextEditingController();
  final TextEditingController _cupomController = TextEditingController();
  final TextEditingController _condicaoController = TextEditingController();

  bool _carregando = false;
  String? _titulo, _preco, _imagemUrl;

  Future<void> _analisarLink() async {
    if (_linkController.text.isEmpty) return;
    setState(() {
      _carregando = true;
      _titulo = null;
    });

    try {
      final response = await http.get(Uri.parse(_linkController.text));
      if (response.statusCode == 200) {
        var doc = parser.parse(response.body);
        setState(() {
          _titulo = doc.getElementsByTagName('title').isNotEmpty
              ? doc.getElementsByTagName('title')[0].text
              : 'Oferta!';
          var img =
              doc.querySelector('#landingImage') ??
              doc.querySelector('.a-dynamic-image');
          _imagemUrl = img?.attributes['src'];
          var price =
              doc.querySelector('.a-price .a-offscreen') ??
              doc.querySelector('.a-color-price');
          _preco = price?.text?.trim() ?? 'Ver no site';
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Erro na conexão')));
    } finally {
      setState(() => _carregando = false);
    }
  }

  Future<void> _compartilharComFoto() async {
    setState(() => _carregando = true);

    String textoFinal =
        "🔥 *OFERTA IMPERDÍVEL* 🔥\n\n"
        "📦 ${_titulo}\n"
        "💰 *${_preco}*\n"
        "${_condicaoController.text.isNotEmpty ? '💳 ' + _condicaoController.text + '\n' : ''}"
        "${_cupomController.text.isNotEmpty ? '🎟️ Cupom: ' + _cupomController.text + '\n' : ''}"
        "\n🔗 Link da oferta: ${_linkController.text}";

    try {
      if (_imagemUrl != null && _imagemUrl!.startsWith('http')) {
        final response = await http.get(Uri.parse(_imagemUrl!));
        final dir = await getTemporaryDirectory();
        final file = File(p.join(dir.path, 'produto_oferta.png'));
        await file.writeAsBytes(response.bodyBytes);

        await Share.shareXFiles([XFile(file.path)], text: textoFinal);
      } else {
        await Share.share(textoFinal);
      }
    } catch (e) {
      String textoWeb = "$textoFinal\n\n🖼️ Visualizar imagem: $_imagemUrl";
      await Share.share(textoWeb);
    } finally {
      setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pine Share - V1 PRO')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(
              controller: _linkController,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Link do Produto',
              ),
            ),
            const SizedBox(height: 10),
            _carregando
                ? const CircularProgressIndicator()
                : ElevatedButton(
                    onPressed: _analisarLink,
                    child: const Text('Analisar'),
                  ),
            if (_titulo != null) ...[
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      if (_imagemUrl != null)
                        Image.network(_imagemUrl!, height: 100),
                      Text(
                        _titulo!,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        _preco!,
                        style: const TextStyle(
                          fontSize: 22,
                          color: Colors.green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextField(
                        controller: _condicaoController,
                        decoration: const InputDecoration(
                          labelText: 'Ex: 10x sem juros',
                        ),
                      ),
                      TextField(
                        controller: _cupomController,
                        decoration: const InputDecoration(labelText: 'Cupom'),
                      ),
                      const SizedBox(height: 15),
                      ElevatedButton.icon(
                        onPressed: _compartilharComFoto,
                        icon: const Icon(Icons.share),
                        label: const Text('Compartilhar OFERTA COMPLETA'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(50),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
