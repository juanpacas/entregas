import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'package:csv/csv.dart';
import 'main.dart'; // Tu instancia global de 'pb'

class ClientesView extends StatefulWidget {
  final String searchQuery;
  const ClientesView({super.key, required this.searchQuery});

  @override
  State<ClientesView> createState() => _ClientesViewState();
}

class _ClientesViewState extends State<ClientesView> {
  List<RecordModel> items = [];
  bool isLoading = true;

  // Colores Institucionales (Iguales a Entregas)
  final Color darkBlue = const Color(0xFF1A233A);
  final Color accentBlue = const Color(0xFF3B72FF);
  final Color bgLight = const Color(0xFFF4F7FA);

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  @override
  void didUpdateWidget(covariant ClientesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchQuery != widget.searchQuery) {
      fetchData();
    }
  }

  Future<void> fetchData() async {
    setState(() => isLoading = true);
    try {
      String filter = widget.searchQuery.isNotEmpty
          ? 'nombre ~ "${widget.searchQuery}" || ciudad ~ "${widget.searchQuery}"'
          : "";
      final result = await pb
          .collection('clientes')
          .getList(filter: filter, sort: '-created');
      setState(() {
        items = result.items;
        isLoading = false;
      });
    } catch (e) {
      setState(() => isLoading = false);
    }
  }

  // --- LÓGICA DE IMPORTACIÓN Y PLANTILLA ---
  void _descargarPlantilla() {
    List<List<String>> csvData = [
      ["nombre", "ciudad", "direccion", "lat", "lon", "radio"],
      [
        "Finca La Esperanza de todos",
        "Espinal",
        "Vereda San Francisco de asis",
        "4.1500",
        "-74.9000",
        "200",
      ],
    ];
    String csv = const ListToCsvConverter().convert(csvData);
    final bytes = utf8.encode(csv);
    final blob = html.Blob([bytes]);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute("download", "plantilla_clientes.csv")
      ..click();
    html.Url.revokeObjectUrl(url);
  }

  Future<void> _importarCSV() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (result == null) return;
      final bytes = result.files.first.bytes;
      if (bytes == null) return;

      final csvString = utf8.decode(bytes);
      List<List<dynamic>> rows = const CsvToListConverter().convert(csvString);

      setState(() => isLoading = true);
      int creados = 0;
      for (var i = 1; i < rows.length; i++) {
        if (rows[i].isEmpty || rows[i][0].toString().isEmpty) continue;
        await pb
            .collection('clientes')
            .create(
              body: {
                "nombre": rows[i][0].toString(),
                "ciudad": rows[i][1].toString(),
                "direccion": rows[i][2].toString(),
                "lat": double.tryParse(rows[i][3].toString()) ?? 0.0,
                "lon": double.tryParse(rows[i][4].toString()) ?? 0.0,
                "radio": int.tryParse(rows[i][5].toString()) ?? 100,
              },
            );
        creados++;
      }
      _mostrarMensaje("Se cargaron $creados clientes.");
      fetchData();
    } catch (e) {
      _mostrarMensaje("Error: $e");
    } finally {
      setState(() => isLoading = false);
    }
  }

  // --- FORMULARIO CON MAPA ---
  void _abrirFormulario({RecordModel? cliente}) {
    final nombreCtrl = TextEditingController(
      text: cliente?.data['nombre'] ?? '',
    );
    final ciudadCtrl = TextEditingController(
      text: cliente?.data['ciudad'] ?? '',
    );
    final dirCtrl = TextEditingController(
      text: cliente?.data['direccion'] ?? '',
    );
    final latCtrl = TextEditingController(
      text: cliente?.data['lat']?.toString() ?? '4.6097',
    );
    final lonCtrl = TextEditingController(
      text: cliente?.data['lon']?.toString() ?? '-74.0817',
    );

    LatLng pos = LatLng(double.parse(latCtrl.text), double.parse(lonCtrl.text));
    final mapCtrl = MapController();

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(cliente == null ? "Registrar Cliente" : "Editar Cliente"),
          content: SizedBox(
            width: 950,
            height: 550,
            child: Row(
              children: [
                Expanded(
                  flex: 1,
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        _input(nombreCtrl, "Nombre"),
                        _input(ciudadCtrl, "Ciudad"),
                        _input(
                          dirCtrl,
                          "Dirección/Vereda",
                          icon: Icons.search,
                          onIconPressed: () async {
                            final res = await http.get(
                              Uri.parse(
                                "https://nominatim.openstreetmap.org/search?q=${dirCtrl.text}, ${ciudadCtrl.text}, Colombia&format=json&limit=1",
                              ),
                            );
                            final data = jsonDecode(res.body);
                            if (data.isNotEmpty) {
                              setModalState(() {
                                pos = LatLng(
                                  double.parse(data[0]['lat']),
                                  double.parse(data[0]['lon']),
                                );
                                latCtrl.text = pos.latitude.toString();
                                lonCtrl.text = pos.longitude.toString();
                                mapCtrl.move(pos, 16);
                              });
                            }
                          },
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _input(latCtrl, "Latitud", readOnly: true),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _input(
                                lonCtrl,
                                "Longitud",
                                readOnly: true,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const VerticalDivider(),
                Expanded(
                  flex: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(15),
                    child: FlutterMap(
                      mapController: mapCtrl,
                      options: MapOptions(
                        initialCenter: pos,
                        initialZoom: 15,
                        // --- ESTA ES LA LÍNEA QUE DEBES AGREGAR ---
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag
                              .all, // Habilita zoom, rotación y arrastre
                        ),
                        onTap: (tap, point) async {
                          setModalState(() {
                            pos = point;
                            latCtrl.text = point.latitude.toString();
                            lonCtrl.text = point.longitude.toString();
                          });
                          final res = await http.get(
                            Uri.parse(
                              "https://nominatim.openstreetmap.org/reverse?format=json&lat=${point.latitude}&lon=${point.longitude}",
                            ),
                          );
                          final data = jsonDecode(res.body);
                          if (data['address'] != null) {
                            setModalState(
                              () => dirCtrl.text = data['display_name']
                                  .toString()
                                  .split(',')[0],
                            );
                          }
                        },
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: pos,
                              child: const Icon(
                                Icons.location_on,
                                color: Colors.red,
                                size: 40,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancelar"),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: darkBlue,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final body = {
                  "nombre": nombreCtrl.text,
                  "ciudad": ciudadCtrl.text,
                  "direccion": dirCtrl.text,
                  "lat": double.parse(latCtrl.text),
                  "lon": double.parse(lonCtrl.text),
                  "radio": 200,
                };
                if (cliente == null) {
                  await pb.collection('clientes').create(body: body);
                } else {
                  await pb
                      .collection('clientes')
                      .update(cliente.id, body: body);
                }
                Navigator.pop(context);
                fetchData();
              },
              child: const Text("Guardar"),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgLight,
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          children: [
            _buildHeader(),
            const SizedBox(height: 20),
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _buildTable(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          "Gestión de Clientes",
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: darkBlue,
          ),
        ),
        Row(
          children: [
            ElevatedButton.icon(
              onPressed: () => _abrirFormulario(),
              icon: const Icon(Icons.add),
              label: const Text("Nuevo Cliente"),
              style: ElevatedButton.styleFrom(
                backgroundColor: accentBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: _importarCSV,
              icon: const Icon(Icons.upload_file),
              label: const Text("Carga Masiva"),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconButton(
              onPressed: _descargarPlantilla,
              icon: const Icon(Icons.help_outline),
              tooltip: "Descargar Plantilla CSV",
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTable() {
    if (items.isEmpty) {
      return const Center(child: Text("No se encontraron clientes."));
    }
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 15),
        ],
      ),
      child: ListView.separated(
        itemCount: items.length,
        separatorBuilder: (c, i) => const Divider(height: 1),
        itemBuilder: (context, i) {
          final item = items[i];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            leading: CircleAvatar(
              backgroundColor: bgLight,
              child: Icon(Icons.agriculture, color: darkBlue),
            ),
            title: Text(
              item.data['nombre'],
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              "${item.data['ciudad']} | ${item.data['direccion']}",
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _abrirFormulario(cliente: item),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.redAccent,
                  ),
                  onPressed: () async {
                    await pb.collection('clientes').delete(item.id);
                    fetchData();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _input(
    TextEditingController c,
    String l, {
    IconData? icon,
    VoidCallback? onIconPressed,
    bool readOnly = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: c,
        readOnly: readOnly,
        decoration: InputDecoration(
          labelText: l,
          border: const OutlineInputBorder(),
          suffixIcon: icon != null
              ? IconButton(icon: Icon(icon), onPressed: onIconPressed)
              : null,
        ),
      ),
    );
  }

  void _mostrarMensaje(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}
