import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'dart:html' as html;
import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'main.dart'; // Tu instancia de pb
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher/url_launcher_string.dart'; // Opcional, pero recomendada

class PedidosCRUDView extends StatefulWidget {
  final String searchQuery; // Agrega esta línea

  // Actualiza el constructor para que pida la búsqueda
  const PedidosCRUDView({super.key, required this.searchQuery});

  @override
  State<PedidosCRUDView> createState() => _PedidosCRUDViewState();
}

class _PedidosCRUDViewState extends State<PedidosCRUDView> {
  List<RecordModel> pedidos = [];
  List<RecordModel> clientes = [];
  List<RecordModel> vendedores = []; // Usuarios con rol 'vendedor'
  List<RecordModel> bodegas = [];
  Map<String, RecordModel> asignacionesMap = {};
  bool isLoading = true;
  List<RecordModel> pedidosFiltrados =
      []; // Esta es la que se mostrará en el Grid
  TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadData();
  }

  @override
  void didUpdateWidget(covariant PedidosCRUDView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Si el texto de búsqueda enviado desde main.dart cambió...
    if (oldWidget.searchQuery != widget.searchQuery) {
      _ejecutarFiltroLocal(widget.searchQuery);
    }
  }

  // Función para filtrar la lista que ya tenemos en memoria
  void _ejecutarFiltroLocal(String query) {
    setState(() {
      if (query.isEmpty) {
        pedidosFiltrados = pedidos; // Si no hay búsqueda, mostramos todo
      } else {
        pedidosFiltrados = pedidos.where((p) {
          final nombreCliente =
              p.expand['cliente']?[0].data['nombre']
                  ?.toString()
                  .toLowerCase() ??
              "";
          final codPedido =
              p.data['codigo_pedido']?.toString().toLowerCase() ?? "";
          final term = query.toLowerCase();

          return nombreCliente.contains(term) || codPedido.contains(term);
        }).toList();
      }
    });
  }

  Future<void> _abrirMapa(double lat, double lng) async {
    final Uri url = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$lat,$lng',
    );
    if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw Exception('No se pudo abrir el mapa: $url');
    }
  }

  Future<void> loadData() async {
    setState(() => isLoading = true);
    try {
      // IMPORTANTE: Añadimos el expand para traer los nombres de las otras tablas
      final resPedidos = await pb
          .collection('pedidos')
          .getFullList(
            sort: '-created',
            expand: 'cliente,vendedor,bodega_id', // Expandimos las 3 relaciones
          );
      final resClientes = await pb
          .collection('clientes')
          .getFullList(sort: 'nombre');
      final resVendedores = await pb
          .collection('usuarios')
          .getFullList(filter: 'rol = "vendedor"', sort: 'nombre');
      final resBodegas = await pb.collection('bodegas').getFullList();

      // Traemos las asignaciones para verificar bloqueos
      final resAsignaciones = await pb.collection('asignaciones').getFullList();

      // Mapeamos por código de pedido para búsqueda rápida
      Map<String, RecordModel> tempMap = {};
      for (var asig in resAsignaciones) {
        tempMap[asig.data['pedido_id']] = asig;
      }

      setState(() {
        pedidos = resPedidos;
        asignacionesMap = tempMap;
        clientes = resClientes;
        vendedores = resVendedores;
        bodegas = resBodegas;
        isLoading = false;
        pedidosFiltrados = resPedidos; // <-- Muy importante
      });
    } catch (e) {
      debugPrint("Error cargando datos: $e");
    }
  }

  bool _estaBloqueado(RecordModel pedido) {
    bool entregado = pedido.data['entregado'] ?? false;
    String codigo = pedido.data['codigo_pedido'] ?? "";

    // Lógica de bloqueo por asignación
    final asig = asignacionesMap[codigo];
    bool tieneConductorYPendiente = false;
    if (asig != null) {
      final conductor = asig.data['conductor']?.toString() ?? "";
      final estado = asig.data['estado']?.toString() ?? "";
      if (conductor.isNotEmpty && estado == "Pendiente") {
        tieneConductorYPendiente = true;
      }
    }

    return entregado || tieneConductorYPendiente;
  }

  void _filtrarPedidos(String query) {
    setState(() {
      pedidosFiltrados = pedidos.where((p) {
        final nombreCliente =
            p.expand['cliente']?[0].data['nombre']?.toString().toLowerCase() ??
            "";
        final codPedido =
            p.data['codigo_pedido']?.toString().toLowerCase() ?? "";
        final input = query.toLowerCase();

        return nombreCliente.contains(input) || codPedido.contains(input);
      }).toList();
    });
  }

  // --- FUNCIÓN PARA SUBIR CSV ---
  // --- FUNCIÓN PARA SUBIR CSV CORREGIDA ---
  Future<void> importarCSV() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );

    if (result != null) {
      setState(() => isLoading = true);
      try {
        final input = utf8.decode(result.files.first.bytes!);
        List<List<dynamic>> fields = const CsvToListConverter().convert(input);

        for (var row in fields.skip(1)) {
          if (row.length < 8) continue;

          final String codPedido = row[0].toString();
          final String nomVendedor = row[1].toString().trim();
          final String nomCliente = row[2].toString().trim();
          final String nomBodega = row[3].toString().trim();

          try {
            // 1. BUSCAR IDs POR NOMBRE EN LAS TABLAS CORRECTAS
            // Cambiado de 'usuarios' a 'usuarios_aplicacion' según tu esquema
            final vendRes = await pb
                .collection('usuarios')
                .getFirstListItem('nombre = "$nomVendedor"');

            final cliRes = await pb
                .collection('clientes')
                .getFirstListItem('nombre = "$nomCliente"');

            final bodRes = await pb
                .collection('bodegas')
                .getFirstListItem('nombre_bodega = "$nomBodega"');

            // 2. CREAR EL PEDIDO
            await pb
                .collection('pedidos')
                .create(
                  body: {
                    "codigo_pedido": codPedido,
                    "vendedor": vendRes.id,
                    "cliente": cliRes.id,
                    "direccion_pedido": row[4].toString(),
                    "ciudad_pedido": row[7]
                        .toString(), // Corregido el nombre del campo
                    "latitud_pedido": row[5].toString(),
                    "longitud_pedido": row[6].toString(),
                    "bodega_id": bodRes.id,
                    "entregado": false,
                  },
                );

            // 3. CREAR ASIGNACIÓN AUTOMÁTICA
            await pb
                .collection('asignaciones')
                .create(
                  body: {
                    "pedido_id": codPedido,
                    "bodega_id": bodRes.id,
                    "estado": "Pendiente",
                  },
                );
          } catch (e) {
            debugPrint(
              "Error en pedido $codPedido: Verifique nombres en CSV vs Base de Datos",
            );
          }
        }

        await loadData();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Importación exitosa")));
      } catch (e) {
        debugPrint("Error general: $e");
      } finally {
        setState(() => isLoading = false);
      }
    }
  }

  void _descargarPlantillaCSV() {
    // 1. Definir los encabezados exactos que espera tu función de importación
    List<List<String>> rows = [
      [
        "codigo_pedido",
        "vendedor_nombre",
        "cliente_nombre",
        "bodega_nombre",
        "direccion_pedido",
        "latitud_pedido",
        "longitud_pedido",
        "ciudad_pedido",
      ],
      // Fila de ejemplo para el auxiliar
      [
        "PED-001",
        "Nombre del Vendedor",
        "Nombre del Cliente",
        "Nombre de la Bodega",
        "Calle 123 #45-67",
        "4.5708",
        "-74.2144",
        "Soacha",
      ],
    ];

    // 2. Convertir a formato CSV
    String csvData = const ListToCsvConverter().convert(rows);

    // 3. Crear el "blob" y disparar la descarga en la web
    final bytes = utf8.encode(csvData);
    final blob = html.Blob([bytes], 'text/csv');
    final url = html.Url.createObjectUrlFromBlob(blob);

    final anchor = html.AnchorElement(href: url)
      ..setAttribute("download", "plantilla_pedidos.csv")
      ..click();

    html.Url.revokeObjectUrl(url);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Plantilla descargada. Use nombres exactos del sistema."),
      ),
    );
  }

  // --- FORMULARIO DE EDICIÓN / CREACIÓN ---
  void _mostrarFormulario({RecordModel? pedido}) {
    // Verificación de bloqueo por placa o entrega
    if (pedido != null) {
      bool entregado = pedido.data['entregado'] ?? false;
      String placa = pedido.data['placa']?.toString() ?? "";
      if (entregado || placa.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Pedido bloqueado: ya está en proceso de despacho"),
          ),
        );
        return;
      }
    }

    // Controladores para los nuevos campos
    final codCtrl = TextEditingController(text: pedido?.data['codigo_pedido']);
    final dirCtrl = TextEditingController(
      text: pedido?.data['direccion_pedido'],
    );
    final ciudadpedidoCtrl = TextEditingController(
      text: pedido?.data['ciudad_pedido'],
    ); // NUEVO
    final latCtrl = TextEditingController(
      text: pedido?.data['latitud_pedido']?.toString(),
    ); // NUEVO
    final lngCtrl = TextEditingController(
      text: pedido?.data['longitud_pedido']?.toString(),
    ); // NUEVO

    String? clienteId = pedido?.data['cliente'];
    String? vendedorId = pedido?.data['vendedor'];
    String? bodegaId = pedido?.data['bodega_id']; // NUEVO

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(pedido == null ? "Nuevo Pedido" : "Editar Pedido"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: codCtrl,
                  decoration: const InputDecoration(
                    labelText: "Código de Pedido",
                  ),
                ),

                DropdownButtonFormField<String>(
                  value: clienteId,
                  decoration: const InputDecoration(labelText: "Cliente"),
                  items: clientes
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.data['nombre']),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setModalState(() => clienteId = val),
                ),

                DropdownButtonFormField<String>(
                  value: vendedorId,
                  decoration: const InputDecoration(labelText: "Vendedor"),
                  items: vendedores
                      .map(
                        (v) => DropdownMenuItem(
                          value: v.id,
                          child: Text(v.data['nombre']),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setModalState(() => vendedorId = val),
                ),

                // NUEVO: ASIGNACIÓN DE BODEGA
                DropdownButtonFormField<String>(
                  value: bodegaId,
                  decoration: const InputDecoration(
                    labelText: "Asignar a Bodega CEDI",
                  ),
                  items: bodegas
                      .map(
                        (b) => DropdownMenuItem(
                          value: b.id,
                          child: Text(b.data['nombre_bodega']),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setModalState(() => bodegaId = val),
                ),

                TextField(
                  controller: ciudadpedidoCtrl,
                  decoration: const InputDecoration(labelText: "Ciudad Pedido"),
                ), // NUEVO
                TextField(
                  controller: dirCtrl,
                  decoration: const InputDecoration(
                    labelText: "Dirección Exacta",
                  ),
                ),

                // CAMPOS DE COORDENADAS
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: latCtrl,
                        decoration: const InputDecoration(labelText: "Latitud"),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: lngCtrl,
                        decoration: const InputDecoration(
                          labelText: "Longitud",
                        ),
                      ),
                    ),
                  ],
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
              onPressed: () async {
                if (codCtrl.text.isEmpty ||
                    clienteId == null ||
                    vendedorId == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Complete los campos obligatorios"),
                    ),
                  );
                  return;
                }

                // Al ser tipo relación, enviamos ÚNICAMENTE los IDs
                final body = {
                  "codigo_pedido": codCtrl.text,
                  "cliente": clienteId, // ID de la colección 'clientes'
                  "vendedor": vendedorId, // ID de la colección 'usuarios'
                  "bodega_id": bodegaId, // ID de la colección 'bodegas'
                  "direccion_pedido": dirCtrl.text,
                  "ciudad_pedido": ciudadpedidoCtrl.text,
                  "latitud_pedido": latCtrl.text,
                  "longitud_pedido": lngCtrl.text,
                  "entregado": false,
                };

                try {
                  if (pedido == null) {
                    await pb.collection('pedidos').create(body: body);
                    // CREACIÓN AUTOMÁTICA EN ASIGNACIONES
                    await pb
                        .collection('asignaciones')
                        .create(
                          body: {
                            "pedido_id": codCtrl
                                .text, // Relacionamos con el ID del pedido
                            "bodega_id":
                                bodegaId, // La bodega que seleccionó el auxiliar
                            "estado":
                                "Pendiente", // Inicia como pendiente para el Jefe de Bodega
                          },
                        );
                  } else {
                    await pb
                        .collection('pedidos')
                        .update(pedido.id, body: body);

                    // Dentro de tu función de guardado en pedidos.dart
                  }
                  Navigator.pop(context);
                  loadData();
                } catch (e) {
                  debugPrint("Error al guardar: $e");
                }
              },
              child: const Text("Guardar Pedido"),
            ),
          ],
        ),
      ),
    );
  }

  @override
  @override
  Widget build(BuildContext context) {
    // Calculamos el ancho para que sea responsivo
    double width = MediaQuery.of(context).size.width;
    int crossAxisCount = width > 1200 ? 3 : (width > 800 ? 2 : 1);

    return Scaffold(
      backgroundColor: const Color(
        0xFFF0F2F5,
      ), // Fondo gris suave tipo Facebook/Enterprise
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        title: const Text(
          "Gestión de Pedidos",
          style: TextStyle(
            color: Color(0xFF1A1A1A),
            fontWeight: FontWeight.bold,
            fontSize: 24,
          ),
        ),
        actions: [
          // Botón para Descargar Plantilla
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: IconButton(
              tooltip: "Descargar Plantilla CSV",
              onPressed: _descargarPlantillaCSV,
              icon: const Icon(
                Icons.file_download_outlined,
                color: Color(0xFF2A5298),
                size: 28,
              ),
            ),
          ),
          // Tu botón de subir que ya tienes
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: IconButton(
              tooltip: "Subir Pedidos CSV",
              onPressed: importarCSV,
              icon: const Icon(
                Icons.cloud_upload_rounded,
                color: Color(0xFF2A5298),
                size: 28,
              ),
            ),
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 3))
          : Column(
              children: [
                // Barra de búsqueda integrada opcional o espacio de métricas
                _buildHeaderStats(),
                Expanded(
                  child: GridView.builder(
                    itemCount: pedidosFiltrados
                        .length, // Usa la lista que se actualiza con el filtro
                    itemBuilder: (context, i) =>
                        _buildPedidoCard(pedidosFiltrados[i]),
                    padding: const EdgeInsets.all(24),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: MediaQuery.of(context).size.width > 1200
                          ? 3
                          : 2, // 3 columnas en pantallas grandes
                      crossAxisSpacing: 24,
                      mainAxisSpacing: 24,
                      mainAxisExtent:
                          220, // Altura controlada para evitar que se estiren feo
                    ),
                  ),
                ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _mostrarFormulario(),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 4,
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text(
          "NUEVO PEDIDO",
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildPedidoCard(RecordModel p) {
    final bloqueado = _estaBloqueado(p);
    final esEntregado = p.data['entregado'] ?? false;

    // Datos expandidos y campos de la tabla
    final nombreCliente =
        p.expand['cliente']?[0].data['nombre'] ?? "Sin cliente";
    final nombreVendedor =
        p.expand['vendedor']?[0].data['nombre'] ?? "No asignado";
    final nombreBodega =
        p.expand['bodega_id']?[0].data['nombre_bodega'] ?? "Sin Bodega";

    final codPedido = p.data['codigo_pedido'] ?? "S/N";
    final direccion = p.data['direccion_pedido'] ?? "Sin dirección";
    final ciudad = p.data['ciudad_pedido'] ?? "";

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ENCABEZADO: REF y BADGE
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Pedido #: $codPedido",
                  style: const TextStyle(
                    color: Color(0xFF2A5298),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                _buildStatusBadge(esEntregado, bloqueado),
              ],
            ),
          ),

          // CUERPO: CLIENTE (Resaltado)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              nombreCliente.toUpperCase(),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Color(0xFF1A1A1A),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),

          const SizedBox(height: 12),

          // INFORMACIÓN ADICIONAL (Vendedor y Bodega)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                _buildInfoRow(Icons.person_outline, "Vendedor", nombreVendedor),
                const SizedBox(height: 6),
                _buildInfoRow(
                  Icons.inventory_2_outlined,
                  "Bodega",
                  nombreBodega,
                ),
              ],
            ),
          ),

          const Spacer(),

          // FOOTER: DIRECCIÓN Y ACCIÓN
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFFF8F9FA),
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.location_on_rounded,
                  size: 18,
                  color: Colors.redAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    // Hacemos la dirección clickeable
                    onTap: () {
                      // Extraemos coordenadas de los datos del pedido
                      final lat =
                          double.tryParse(
                            p.data['latitud_pedido']?.toString() ?? '0',
                          ) ??
                          0.0;
                      final lng =
                          double.tryParse(
                            p.data['longitud_pedido']?.toString() ?? '0',
                          ) ??
                          0.0;

                      if (lat != 0.0 && lng != 0.0) {
                        _abrirMapa(lat, lng);
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              "Este pedido no tiene coordenadas válidas",
                            ),
                          ),
                        );
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          "$ciudad - CLIC PARA VER MAPA",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 10,
                            color: Colors.blueAccent,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          direccion,
                          style: TextStyle(
                            color: Colors.grey[800],
                            fontSize: 12,
                            decoration: TextDecoration
                                .underline, // Visualmente indica que es un link
                            decorationColor: Colors.grey[400],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                _buildEditButton(p, bloqueado, esEntregado),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Widget auxiliar para filas de información técnica
  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 14, color: Colors.grey[600]),
        const SizedBox(width: 8),
        Text(
          "$label: ",
          style: TextStyle(
            color: Colors.grey[600],
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: Color(0xFF2D3436),
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // ESTA ES LA QUE TE FALTA Y MARCA EL ERROR EN ROJO
  Widget _buildEditButton(RecordModel p, bool bloqueado, bool esEntregado) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: (bloqueado || esEntregado)
            ? null
            : () => _mostrarFormulario(pedido: p),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: (bloqueado || esEntregado)
                ? Colors.transparent
                : Colors.blue.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            (bloqueado || esEntregado)
                ? Icons.lock_outline_rounded
                : Icons.edit_rounded,
            color: (bloqueado || esEntregado)
                ? Colors.grey[400]
                : Colors.blue[700],
            size: 20,
          ),
        ),
      ),
    );
  }

  // TAMBIÉN ASEGÚRATE DE TENER ESTA PARA LOS ESTADOS
  Widget _buildStatusBadge(bool entregado, bool bloqueado) {
    String text = "DISPONIBLE";
    Color color = Colors.blue.withOpacity(0.1);
    Color textColor = Colors.blue[800]!;

    if (entregado) {
      text = "ENTREGADO";
      color = Colors.green.withOpacity(0.1);
      textColor = Colors.green[800]!;
    } else if (bloqueado) {
      text = "DESPACHANDO";
      color = Colors.orange.withOpacity(0.1);
      textColor = Colors.orange[800]!;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: textColor,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildHeaderStats() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Row(
        children: [
          _miniStat("Total", pedidos.length.toString(), Colors.blue),
          const SizedBox(width: 15),
          _miniStat(
            "Entregados",
            pedidos.where((p) => p.data['entregado'] == true).length.toString(),
            Colors.green,
          ),
          const SizedBox(width: 15),
          _miniStat(
            "Pendientes",
            pedidos.where((p) => p.data['entregado'] != true).length.toString(),
            Colors.orange,
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ],
      ),
    );
  }

  // Widget para el botón de edición
}
