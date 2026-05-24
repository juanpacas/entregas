import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:intl/intl.dart';
import 'main.dart'; // Tu instancia de pb que usa AsyncAuthStore[cite: 4, 6]
import 'dart:html'
    as html; // Necesario para abrir el documento en una pestaña nueva[cite: 4]

import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';

class AsignacionesView extends StatefulWidget {
  final String searchQuery;
  const AsignacionesView({super.key, required this.searchQuery});

  @override
  State<AsignacionesView> createState() => _AsignacionesViewState();
}

class _AsignacionesViewState extends State<AsignacionesView> {
  List<RecordModel> asignaciones = [];
  List<RecordModel> conductores = [];
  bool isLoading = true;

  // Estilo visual Eurosemillas[cite: 5, 6]
  final Color darkBlue = const Color(0xFF1A233A);
  final Color accentBlue = const Color(0xFF3B72FF);
  final Color bgLight = const Color(0xFFF4F7FA);

  @override
  void initState() {
    super.initState();
    _inicializarCarga();
  }

  Future<void> _inicializarCarga() async {
    await fetchConductores();
    await fetchData();
  }

  @override
  void didUpdateWidget(covariant AsignacionesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchQuery != widget.searchQuery) {
      fetchData();
    }
  }

  /// Carga la lista de conductores disponibles para el Dropdown[cite: 5, 6]
  Future<void> fetchConductores() async {
    try {
      final result = await pb
          .collection('usuarios')
          .getFullList(filter: 'rol = "conductor"');
      setState(() {
        conductores = result;
      });
    } catch (e) {
      debugPrint("Error al cargar conductores: $e");
    }
  }

  /// Carga las asignaciones filtradas según el rol y bodega del usuario logueado[cite: 3, 6]
  Future<void> fetchData() async {
    setState(() => isLoading = true);
    try {
      final authModel = pb.authStore.model as RecordModel?;
      final String? userRole = authModel?.data['rol'];
      final String? userBodegaId = authModel?.data['bodega_id'];

      List<String> filters = [];

      // 1. Filtro de búsqueda por texto
      if (widget.searchQuery.isNotEmpty) {
        filters.add('pedido_id ~ "${widget.searchQuery}"');
      }

      // 2. Lógica de Superadmin vs Jefe de Bodega
      // Si el rol es superadmin o admin, NO agregamos filtro de bodega (ve todo)
      if (userRole != 'superadmin' && userRole != 'admin') {
        if (userBodegaId != null && userBodegaId.isNotEmpty) {
          filters.add('bodega_id = "$userBodegaId"');
        } else {
          // Si es un rol restringido pero no tiene bodega asignada
          filters.add('id = "sin_asignacion_de_bodega"');
        }
      }

      // Construcción del filtro final
      String finalFilter = filters.join(' && ');

      final result = await pb
          .collection('asignaciones')
          .getList(
            sort: '-created', // PocketBase ordena por UTC, pero aquí lo traemos
            expand: 'bodega_id,conductor_id',
            filter: finalFilter.isEmpty ? "" : finalFilter,
          );

      setState(() {
        asignaciones = result.items;
        isLoading = false;
      });
    } catch (e) {
      debugPrint("Error en fetchData: $e");
      setState(() => isLoading = false);
    }
  }

  /// Lógica de gestión: Valida si ya existen datos antes de abrir el formulario[cite: 5]
  void _gestionarAsignacion(RecordModel asignacion) {
    if (conductores.isEmpty) {
      fetchConductores();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Cargando conductores... reintente.")),
      );
      return;
    }

    // Verificamos si ya tiene el proceso completo[cite: 5]
    final bool tieneConductor =
        asignacion.data['conductor_id'] != null &&
        asignacion.data['conductor_id'] != "";
    final bool tienePlaca =
        asignacion.data['placa'] != null && asignacion.data['placa'] != "";
    final bool tieneDoc =
        asignacion.data['documento_despacho'] != null &&
        asignacion.data['documento_despacho'] != "";

    if (tieneConductor && tienePlaca && tieneDoc) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: Colors.green),
              SizedBox(width: 10),
              Text("Ya gestionado"),
            ],
          ),
          content: const Text(
            "Este pedido ya tiene un conductor, placa y documento asignado. ¿Desea modificar la información existente?",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cerrar"),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                _abrirFormularioModal(asignacion);
              },
              child: const Text("Editar de todos modos"),
            ),
          ],
        ),
      );
    } else {
      _abrirFormularioModal(asignacion);
    }
  }

  /// Modal de edición con visualización de documento previo[cite: 5, 6]
  void _abrirFormularioModal(RecordModel asignacion) {
    String? conductorSeleccionado = asignacion.data['conductor_id'];
    PlatformFile? archivoNuevo;
    final placaController = TextEditingController(
      text: asignacion.data['placa'] ?? "",
    );
    String selectedEstado = asignacion.data['estado'] ?? "Pendiente";

    // Validar si el conductor actual existe en la lista cargada[cite: 5, 6]
    if (conductorSeleccionado != null &&
        !conductores.any((c) => c.id == conductorSeleccionado)) {
      conductorSeleccionado = null;
    }

    // Obtener URL del documento actual si existe[cite: 4, 5]
    String? urlDocActual;
    if (asignacion.data['documento_despacho'] != null &&
        asignacion.data['documento_despacho'] != "") {
      urlDocActual = pb.files
          .getUrl(asignacion, asignacion.data['documento_despacho'])
          .toString();
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text("Completar Despacho: ${asignacion.data['pedido_id']}"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: conductorSeleccionado,
                  hint: const Text("Seleccione un conductor"),
                  items: conductores
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.data['nombre'] ?? "Sin nombre"),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    setModalState(() {
                      conductorSeleccionado = val;
                      final elegido = conductores.firstWhere(
                        (e) => e.id == val,
                      );
                      placaController.text = elegido.data['placa'] ?? "";
                    });
                  },
                  decoration: const InputDecoration(
                    labelText: "Conductor",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 15),
                TextField(
                  controller: placaController,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: "Placa del Vehículo",
                    filled: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 15),
                DropdownButtonFormField<String>(
                  value: selectedEstado,
                  items: ["Pendiente", "En Camino", "Entregado"]
                      .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                      .toList(),
                  onChanged: (val) =>
                      setModalState(() => selectedEstado = val!),
                  decoration: const InputDecoration(
                    labelText: "Estado del Pedido",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                const Divider(),
                const Text(
                  "Documentación de Despacho",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),

                // Si ya existe un documento, mostrar botón para verlo[cite: 5]
                if (urlDocActual != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ActionChip(
                      avatar: const Icon(
                        Icons.picture_as_pdf,
                        size: 18,
                        color: Colors.red,
                      ),
                      label: const Text("Ver documento actual"),
                      onPressed: () =>
                          html.window.open(urlDocActual!, '_blank'),
                    ),
                  ),

                InkWell(
                  onTap: () async {
                    FilePickerResult? res = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['pdf', 'jpg', 'png'],
                      withData: true,
                    );
                    if (res != null)
                      setModalState(() => archivoNuevo = res.files.first);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: archivoNuevo != null
                            ? Colors.green
                            : Colors.grey.shade400,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      color: archivoNuevo != null
                          ? Colors.green.shade50
                          : Colors.grey.shade100,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          archivoNuevo != null
                              ? Icons.check_circle
                              : Icons.upload_file,
                          color: archivoNuevo != null
                              ? Colors.green
                              : Colors.grey,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            archivoNuevo?.name ??
                                (urlDocActual != null
                                    ? "Reemplazar documento"
                                    : "Subir PDF o Imagen"),
                          ),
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
              onPressed: () async {
                try {
                  // 1. Actualizar la asignación principal[cite: 6]
                  final bodyAsignacion = {
                    "conductor_id": conductorSeleccionado,
                    "placa": placaController.text,
                    "estado": "En Camino",
                  };

                  List<http.MultipartFile> files = [];
                  if (archivoNuevo != null) {
                    files.add(
                      http.MultipartFile.fromBytes(
                        'documento_despacho',
                        archivoNuevo!.bytes!,
                        filename: archivoNuevo!.name,
                      ),
                    );
                  }

                  await pb
                      .collection('asignaciones')
                      .update(
                        asignacion.id,
                        body: bodyAsignacion,
                        files: files,
                      );

                  // 2. Buscar el ID del cliente en la tabla pedidos
                  final String codigoBuscado = asignacion.data['pedido_id'];
                  final pedidoOriginal = await pb
                      .collection('pedidos')
                      .getFirstListItem('codigo_pedido = "$codigoBuscado"');
                  final String? idClienteReal = pedidoOriginal.data['cliente'];

                  // 3. LÓGICA DE ACTUALIZACIÓN O CREACIÓN EN ENTREGAS
                  try {
                    // Buscamos si ya existe una entrega para esta asignación
                    final entregaExistente = await pb
                        .collection('entregas_duplicate')
                        .getFirstListItem('asignacion_id = "${asignacion.id}"');

                    // SI EXISTE: Actualizamos los datos del conductor y placa[cite: 5, 6]
                    final bodyUpdateEntrega = {
                      "conductor_id": conductorSeleccionado,
                      "placa": placaController.text,
                      "cliente": idClienteReal,
                      "estado": "pendiente",
                      "estado_entrega": "pendiente",
                    };

                    await pb
                        .collection('entregas_duplicate')
                        .update(entregaExistente.id, body: bodyUpdateEntrega);
                    debugPrint("Registro de entrega actualizado");
                  } catch (e) {
                    // SI NO EXISTE: Creamos el registro por primera vez[cite: 5, 6]
                    if (idClienteReal != null) {
                      final bodyNewEntrega = {
                        "asignacion_id": asignacion.id,
                        "conductor_id": conductorSeleccionado,
                        "cliente": idClienteReal,
                        "pedido_id": codigoBuscado,
                        "estado": "pendiente",
                        "estado_entrega": "pendiente",
                        "fecha_salida": DateTime.now().toIso8601String(),
                        "placa": placaController.text,
                      };

                      await pb
                          .collection('entregas_duplicate')
                          .create(body: bodyNewEntrega);
                      debugPrint("Nuevo registro de entrega creado");
                    }
                  }

                  Navigator.pop(context);
                  fetchData();

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text("Gestión sincronizada correctamente"),
                    ),
                  );
                } catch (e) {
                  debugPrint("Error general: $e");
                }
              },
              child: const Text("Guardar Despacho"),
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Mis Asignaciones de Bodega",
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: darkBlue,
                  ),
                ),
                IconButton(
                  onPressed: fetchData,
                  icon: const Icon(Icons.refresh),
                  color: accentBlue,
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _buildListaAsignaciones(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListaAsignaciones() {
    if (asignaciones.isEmpty)
      return const Center(child: Text("No hay pedidos asignados a su bodega."));
    return ListView.builder(
      itemCount: asignaciones.length,
      itemBuilder: (context, i) {
        final asig = asignaciones[i];
        final String nombreBodega =
            asig.expand['bodega_id']?[0].data['nombre_bodega'] ?? "Desconocida";
        final String conductor =
            asig.expand['conductor_id']?[0].data['nombre'] ?? "Sin asignar";
        final String estado = asig.data['estado'] ?? "Pendiente";
        // 1. Convertir el String de PocketBase a DateTime
        DateTime fechaCreacionUtc = DateTime.parse(asig.created);

        // 2. Convertir a la hora local del dispositivo (Colombia UTC-5)
        DateTime fechaColombia = fechaCreacionUtc.toLocal();

        // 3. Formatear para el usuario
        String fechaFormateada = DateFormat(
          'dd/MM/yyyy - hh:mm a',
        ).format(fechaColombia);

        return Card(
          elevation: 2,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: _buildIndicadorEstado(estado),
            title: Text(
              "Pedido: ${asig.data['pedido_id']}",
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              "Fecha: $fechaFormateada\nBodega: $nombreBodega\nConductor: $conductor",
            ),
            trailing: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: accentBlue,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _gestionarAsignacion(asig),
              child: const Text("Gestionar"),
            ),
          ),
        );
      },
    );
  }

  Widget _buildIndicadorEstado(String estado) {
    Color c = (estado == "Entregado")
        ? Colors.green
        : (estado == "En Camino" ? Colors.orange : Colors.blue);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: c.withOpacity(0.1),
        shape: BoxShape.circle,
      ),
      child: Icon(Icons.local_shipping, color: c, size: 20),
    );
  }
}
