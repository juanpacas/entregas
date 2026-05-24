import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import 'package:csv/csv.dart';
import 'main.dart'; // Asegúrate de que aquí esté tu instancia de 'pb'

class EntregasDuplicateView extends StatefulWidget {
  final DateTime fechaInicio; // Nuevo
  final DateTime fechaFin; // Nuevo
  final String searchQuery;

  const EntregasDuplicateView({
    super.key,
    required this.fechaInicio,
    required this.fechaFin,
    required this.searchQuery,
  });

  @override
  State<EntregasDuplicateView> createState() => _EntregasDuplicateViewState();
}

class _EntregasDuplicateViewState extends State<EntregasDuplicateView> {
  List<RecordModel> items = [];
  bool isLoading = true;
  String filtroActivo = "Todos";

  // Colores del diseño ENTREGAS
  final Color darkBlue = const Color(0xFF1A233A);
  final Color accentBlue = const Color(0xFF3B72FF);
  final Color bgLight = const Color(0xFFF4F7FA);

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  @override
  void didUpdateWidget(covariant EntregasDuplicateView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Verificamos si cambió la fecha de inicio, la de fin o la búsqueda
    if (oldWidget.fechaInicio != widget.fechaInicio ||
        oldWidget.fechaFin != widget.fechaFin ||
        oldWidget.searchQuery != widget.searchQuery) {
      fetchData();
    }
  }

  Future<void> fetchData() async {
    setState(() => isLoading = true);
    try {
      // Formateamos ambas fechas
      String inicioStr = DateFormat('yyyy-MM-dd').format(widget.fechaInicio);
      String finStr = DateFormat('yyyy-MM-dd').format(widget.fechaFin);

      // Filtro de rango: desde las 00:00 del inicio hasta las 23:59 del fin
      String filter =
          'created >= "$inicioStr 00:00:00" && created <= "$finStr 23:59:59"';

      if (widget.searchQuery.isNotEmpty) {
        filter += ' && (asignacion_id ~ "${widget.searchQuery}")';
      }

      if (filtroActivo == "Satisfechas") {
        filter += ' && estado_entrega = "Satisfactoria"';
      } else if (filtroActivo == "Pendientes") {
        filter += ' && estado_entrega = "pendiente"';
      } else if (filtroActivo == "Devueltas") {
        filter += ' && estado_entrega = "Devuelta"';
      } else if (filtroActivo == "Novedad") {
        filter += ' && estado_entrega = "Novedad"';
      }

      final result = await pb
          .collection('entregas_duplicate')
          .getList(
            filter: filter,
            expand: 'conductor_id,cliente',
            sort: '-created',
          );

      setState(() {
        items = result.items;
        isLoading = false;
      });
    } catch (e) {
      setState(() => isLoading = false);
    }
  }

  void _descargarPlantilla() {
    List<List<String>> csvData = [
      ["asignacion_id", "cedula_conductor", "nombre_cliente", "estado"],
      ["GUIA123", "12345678", "Cliente Ejemplo", "pendiente"],
    ];
    String csv = const ListToCsvConverter().convert(csvData);
    final bytes = utf8.encode(csv);
    final blob = html.Blob([bytes]);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute("download", "plantilla_entregas.csv")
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
      final csvString = utf8.decode(result.files.first.bytes!);
      List<List<dynamic>> rows = const CsvToListConverter().convert(csvString);

      setState(() => isLoading = true);
      for (var i = 1; i < rows.length; i++) {
        try {
          final cond = await pb
              .collection('usuarios_aplicacion')
              .getFirstListItem('cedula = "${rows[i][1]}"');
          final cli = await pb
              .collection('clientes')
              .getFirstListItem('nombre ~ "${rows[i][2]}"');
          await pb
              .collection('entregas_duplicate')
              .create(
                body: {
                  "asignacion_id": rows[i][0].toString(),
                  "conductor_id": cond.id,
                  "cliente": cli.id,
                  "estado": rows[i][3].toString().toLowerCase(),
                  "estado_entrega": rows[i][3].toString().toLowerCase(),
                },
              );
        } catch (e) {
          continue;
        }
      }
      fetchData();
    } catch (e) {
      _mostrarMensaje("Error: $e");
    } finally {
      setState(() => isLoading = false);
    }
  }

  void _abrirFormulario({RecordModel? entrega}) async {
    // --- CARGA DE DATOS ---
    showDialog(
      context: context,
      builder: (c) => const Center(child: CircularProgressIndicator()),
    );

    final conductores = await pb
        .collection('usuarios_aplicacion')
        .getFullList(filter: 'rol = "conductor"');
    final clientes = await pb.collection('clientes').getFullList();
    Navigator.pop(context);

    // --- VARIABLES Y LÓGICA DE BLOQUEO ---
    final numCtrl = TextEditingController(
      text: entrega?.data['asignacion_id'] ?? '',
    );
    // Validamos que el ID del conductor realmente exista en la lista descargada
    String? selCond =
        conductores.any((e) => e.id == entrega?.data['conductor_id'])
        ? entrega?.data['conductor_id']
        : null;

    // Validamos que el ID del cliente realmente exista en la lista descargada
    String? selCli = clientes.any((e) => e.id == entrega?.data['cliente'])
        ? entrega?.data['cliente']
        : null;
    // -----------------------
    final clienteSeleccionado = clientes.firstWhere(
      (c) => c.id == selCli,
      orElse: () =>
          clientes.first, // Si no hay seleccionado, toma el primero por defecto
    );
    String selEst = entrega?.data['estado_entrega'] ?? 'pendiente';

    // Bloqueo: Si es Satisfactoria, Devuelta o Novedad, no se edita
    bool esLectura = ['Satisfactoria', 'Devuelta', 'Novedad'].contains(selEst);
    // Extraemos las coordenadas de la entrega o usamos Bogotá por defecto
    // Extraemos las coordenadas usando los nombres correctos: 'lat' y 'lon'
    double latitud = 4.6097; // Valor por defecto (Bogotá)
    double longitud = -74.0817;

    if (clienteSeleccionado.data['lat'] != null) {
      latitud =
          double.tryParse(clienteSeleccionado.data['lat'].toString()) ?? 4.6097;
    }
    if (clienteSeleccionado.data['lon'] != null) {
      longitud =
          double.tryParse(clienteSeleccionado.data['lon'].toString()) ??
          -74.0817;
    }

    LatLng pos = LatLng(latitud, longitud);
    final mapCtrl = MapController();

    // --- PANEL LATERAL DERECHO ---
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: "Cerrar",
      pageBuilder: (context, anim1, anim2) => const SizedBox(),
      transitionBuilder: (context, anim1, anim2, child) {
        return SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: const Offset(0, 0),
          ).animate(anim1),
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: 500, // Ancho del panel lateral
              height: double.infinity,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                ),
                boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 10)],
              ),
              child: Material(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  bottomLeft: Radius.circular(20),
                ),
                child: Column(
                  children: [
                    // CABECERA DEL PANEL
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: darkBlue,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(20),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            entrega == null
                                ? "Nueva Entrega"
                                : "Detalle de Entrega",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),

                    // CONTENIDO SCROLLABLE
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (esLectura)
                              Container(
                                padding: const EdgeInsets.all(12),
                                // CORRECCIÓN DEL ERROR 'bottom'
                                margin: const EdgeInsets.only(bottom: 20),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.amber.withOpacity(0.3),
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(
                                      Icons.lock,
                                      color: Colors.amber,
                                      size: 20,
                                    ),
                                    SizedBox(width: 10),
                                    Text(
                                      "Modo lectura: Estado finalizado",
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            _sectionTitle("Información General"),
                            const SizedBox(height: 15),
                            TextField(
                              controller: numCtrl,
                              enabled: !esLectura,
                              decoration: const InputDecoration(
                                labelText: "Nº Entrega",
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 15),

                            _buildDropdown(
                              "Conductor",
                              selCond,
                              conductores,
                              (v) => selCond = v,
                              esLectura,
                            ),
                            const SizedBox(height: 15),
                            _buildDropdown(
                              "Cliente",
                              selCli,
                              clientes,
                              (v) => selCli = v,
                              esLectura,
                            ),
                            const SizedBox(height: 15),

                            _sectionTitle("Estado de la Operación"),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              initialValue:
                                  [
                                    'pendiente',
                                    'Satisfactoria',
                                    'Devuelta',
                                    'Novedad',
                                  ].contains(selEst)
                                  ? selEst
                                  : 'pendiente', // Valor por defecto si no coincide
                              items:
                                  [
                                        'pendiente',
                                        'Satisfactoria',
                                        'Devuelta',
                                        'Novedad',
                                      ]
                                      .map(
                                        (e) => DropdownMenuItem(
                                          value: e,
                                          child: Text(e),
                                        ),
                                      )
                                      .toList(),
                              onChanged: esLectura
                                  ? null
                                  : (v) {
                                      setState(() {
                                        selCli =
                                            v; // Actualiza el ID del cliente seleccionado

                                        // Buscamos el nuevo cliente para mover el mapa
                                        final nuevoCliente = clientes
                                            .firstWhere((c) => c.id == v);
                                        double nLat =
                                            nuevoCliente.data['lat']
                                                ?.toDouble() ??
                                            4.6097;
                                        double nLon =
                                            nuevoCliente.data['lon']
                                                ?.toDouble() ??
                                            -74.0817;

                                        pos = LatLng(nLat, nLon);
                                        mapCtrl.move(
                                          pos,
                                          15.0,
                                        ); // Esto mueve la cámara del mapa automáticamente
                                      });
                                    },
                              decoration: const InputDecoration(
                                border: OutlineInputBorder(),
                                labelText: "Estado",
                              ),
                            ),

                            const Divider(height: 40),
                            _sectionTitle("Ubicación Registrada"),
                            const SizedBox(height: 15),
                            SizedBox(
                              height: 250,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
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
                                            size: 35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // EVIDENCIAS (Firma, Foto, Audio)
                            if (entrega != null &&
                                (selEst == 'Satisfactoria' ||
                                    selEst == 'Devuelta' ||
                                    selEst == 'Novedad')) ...[
                              const Divider(height: 40),
                              _sectionTitle("Evidencias Multimedia"),
                              const SizedBox(height: 15),
                              _buildMultimediaSection(entrega),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // BOTONES DE ACCIÓN (Solo se muestran si no es lectura)
                    if (!esLectura)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accentBlue,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(double.infinity, 50),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () async {
                            final d = {
                              "asignacion_id": numCtrl.text,
                              "conductor_id": selCond,
                              "cliente": selCli,
                              "estado": selEst,
                              "estado_entrega": selEst,
                            };
                            if (entrega == null) {
                              await pb
                                  .collection('entregas_duplicate')
                                  .create(body: d);
                            } else {
                              await pb
                                  .collection('entregas_duplicate')
                                  .update(entrega.id, body: d);
                            }
                            Navigator.pop(context);
                            fetchData();
                          },
                          child: const Text(
                            "GUARDAR CAMBIOS",
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionDuration: const Duration(milliseconds: 300),
    );
  }

  // --- FUNCIONES AUXILIARES DE DISEÑO ---
  Widget _sectionTitle(String title) => Text(
    title.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.bold,
      color: Colors.blueGrey,
      letterSpacing: 1.1,
    ),
  );

  Widget _buildDropdown(
    String label,
    String? value,
    List<RecordModel> items,
    Function(String?) onChanged,
    bool disabled,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: items
          .map(
            (e) => DropdownMenuItem(
              value: e.id,
              child: Text(e.data['nombre'] ?? ""),
            ),
          )
          .toList(),
      onChanged: disabled ? null : (v) => onChanged(v),
    );
  }

  Widget _buildMultimediaSection(RecordModel entrega) {
    String baseUrl =
        "https://srv1144174.hstgr.cloud/api/files/${entrega.collectionId}/${entrega.id}";

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _fotoEvidencia(
              "FIRMA CLIENTE",
              entrega.data['firma_cliente'],
              baseUrl,
            ),
            _fotoEvidencia("FOTO ENTREGA", entrega.data['foto'], baseUrl),
          ],
        ),
        const SizedBox(height: 20),
        if (entrega.data['audio_observacion'] != null &&
            entrega.data['audio_observacion'] != "")
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: Colors.blue),
            ),
            tileColor: Colors.blue.withOpacity(0.05),
            leading: const Icon(Icons.mic, color: Colors.blue),
            title: const Text("Audio de Observación"),
            trailing: const Icon(
              Icons.play_circle_fill,
              color: Colors.blue,
              size: 30,
            ),
            onTap: () {
              final url = "$baseUrl/${entrega.data['audio_observacion']}";
              html.window.open(url, "_blank");
            },
          )
        else
          const Text(
            "Sin audio registrado",
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
      ],
    );
  }

  Widget _fotoEvidencia(String titulo, String? fileName, String baseUrl) {
    return Column(
      children: [
        Text(
          titulo,
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 5),
        Container(
          width: 150,
          height: 150,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(12),
            color: Colors.grey.shade100,
          ),
          child: (fileName != null && fileName.isNotEmpty)
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Image.network(
                    "$baseUrl/$fileName",
                    fit: BoxFit.cover,
                    errorBuilder: (c, e, s) =>
                        const Icon(Icons.broken_image, color: Colors.grey),
                  ),
                )
              : const Icon(Icons.image_not_supported, color: Colors.grey),
        ),
      ],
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
            _buildFilters(),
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
          "Gestión de Entregas",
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
              label: const Text("Nueva Entrega"),
              style: ElevatedButton.styleFrom(
                backgroundColor: accentBlue,
                foregroundColor: Colors.white,
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              onPressed: _importarCSV,
              icon: const Icon(Icons.upload_file),
              label: const Text("Importar CSV"),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
              ),
            ),
            IconButton(
              onPressed: _descargarPlantilla,
              icon: const Icon(Icons.download),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilters() {
    return Row(
      children: ["Todos", "Satisfechas", "Pendientes", "Devueltas", "Novedad"]
          .map(
            (o) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(o),
                selected: filtroActivo == o,
                onSelected: (s) {
                  if (s) {
                    setState(() => filtroActivo = o);
                    fetchData();
                  }
                },
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildTable() {
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final e =
            items[i]; // Aquí definimos 'e' para que no salga el error de la foto
        return Card(
          child: ListTile(
            title: Text('No. ' + e.data['pedido_id']),
            subtitle: Text(e.expand['cliente']?.first.data['nombre'] ?? 'N/A'),

            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _statusBadge(e.data['estado']),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: () => _abrirFormulario(entrega: e),
                  child: const Text("Gestionar"),
                ),
                IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () async {
                    await pb.collection('entregas_duplicate').delete(e.id);
                    fetchData();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _statusBadge(String s) {
    Color c = s == 'entregado' ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: c.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(s.toUpperCase(), style: TextStyle(color: c, fontSize: 10)),
    );
  }

  void _mostrarMensaje(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Widget _fotoItem(String etiqueta, String? fileName, String baseUrl) {
    return Column(
      children: [
        Text(
          etiqueta,
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 8),
        Container(
          width: 140,
          height: 140,
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.grey[300]!),
          ),
          child: (fileName != null && fileName.isNotEmpty)
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    "$baseUrl/$fileName",
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.broken_image, color: Colors.grey),
                  ),
                )
              : const Icon(Icons.image_not_supported, color: Colors.grey),
        ),
      ],
    );
  }
}
