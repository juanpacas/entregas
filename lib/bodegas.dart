import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'main.dart'; // Tu instancia de pb

class BodegasView extends StatefulWidget {
  final String searchQuery;
  const BodegasView({super.key, required this.searchQuery});

  @override
  State<BodegasView> createState() => _BodegasViewState();
}

class _BodegasViewState extends State<BodegasView> {
  List<RecordModel> bodegas = [];
  List<RecordModel> jefesDeBodega = [];
  bool isLoading = true;

  final Color darkBlue = const Color(0xFF1A233A);
  final Color accentBlue = const Color(0xFF3B72FF);

  @override
  void didUpdateWidget(covariant BodegasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Si el texto de búsqueda cambió, recargamos los datos
    if (oldWidget.searchQuery != widget.searchQuery) {
      debugPrint("Buscando bodega: ${widget.searchQuery}");
      fetchData();
    }
  }

  @override
  void initState() {
    super.initState();
    _inicializar();
  }

  Future<void> _inicializar() async {
    await fetchJefes();
    await fetchData();
  }

  /// Carga usuarios con rol jefe_bodega de la colección correcta
  Future<void> fetchJefes() async {
    try {
      final result = await pb
          .collection('usuarios') // Cambiado a 'usuarios' según tu imagen
          .getFullList(filter: 'rol = "jefe_bodega"', sort: 'nombre');
      setState(() => jefesDeBodega = result);
    } catch (e) {
      debugPrint("Error al cargar jefes: $e");
    }
  }

  Future<void> fetchData() async {
    setState(() => isLoading = true);
    try {
      final String currentUserId = pb.authStore.model.id;
      debugPrint("ID de usuario actual: $currentUserId");

      // Intentamos obtener el perfil del usuario
      final userRecord = await pb.collection('usuarios').getOne(currentUserId);

      final String? userRole = userRecord.data['rol'];
      final String? userBodegaId = userRecord.data['bodega_id'];

      debugPrint("Rol detectado: $userRole");
      debugPrint("Bodega asignada al usuario: $userBodegaId");

      List<String> filters = [];

      if (widget.searchQuery.isNotEmpty) {
        filters.add('nombre_bodega ~ "${widget.searchQuery}"');
      }

      // LÓGICA DE FILTRADO CORREGIDA
      // Si NO es admin ni superadmin, aplicamos restricción de bodega
      if (userRole != 'admin' && userRole != 'superadmin') {
        if (userBodegaId != null && userBodegaId.isNotEmpty) {
          filters.add('id = "$userBodegaId"');
        } else {
          filters.add('id = "no_asignado"');
        }
      } else {
        debugPrint("Acceso total concedido por rol administrativo");
      }

      String finalFilter = filters.join(' && ');
      debugPrint("Filtro final enviado a PocketBase: '$finalFilter'");

      final result = await pb
          .collection('bodegas')
          .getList(
            sort: 'nombre_bodega',
            expand: 'jefe_bodega',
            filter: finalFilter,
          );

      debugPrint("Bodegas encontradas: ${result.items.length}");

      setState(() {
        bodegas = result.items;
        isLoading = false;
      });
    } catch (e) {
      debugPrint("ERROR CRÍTICO en fetchData: $e");
      setState(() => isLoading = false);
    }
  }

  void _mostrarFormulario({RecordModel? bodega}) {
    final nombreController = TextEditingController(
      text: bodega?.data['nombre_bodega'],
    );
    final ciudadController = TextEditingController(
      text: bodega?.data['ciudad'],
    );
    final ubicacionController = TextEditingController(
      text: bodega?.data['ubicacion'],
    );

    String? idJefeActual = bodega?.data['jefe_bodega'];

    // Validar que el jefe exista en la lista cargada
    if (idJefeActual != null &&
        !jefesDeBodega.any((j) => j.id == idJefeActual)) {
      idJefeActual = null;
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(
            bodega == null ? "Registrar Nueva Bodega" : "Editar Bodega",
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nombreController,
                  decoration: const InputDecoration(labelText: "Nombre Bodega"),
                ),
                TextField(
                  controller: ciudadController,
                  decoration: const InputDecoration(labelText: "Ciudad"),
                ),
                TextField(
                  controller: ubicacionController,
                  decoration: const InputDecoration(labelText: "Dirección"),
                ),
                const SizedBox(height: 15),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: "Seleccionar Jefe",
                    border: OutlineInputBorder(),
                  ),
                  value: idJefeActual,
                  items: jefesDeBodega
                      .map(
                        (u) => DropdownMenuItem(
                          value: u.id,
                          child: Text(u.data['nombre'] ?? "Sin nombre"),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setModalState(() => idJefeActual = val),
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
                if (nombreController.text.isEmpty || idJefeActual == null)
                  return;

                final dataBodega = {
                  "nombre_bodega": nombreController.text,
                  "ciudad": ciudadController.text,
                  "ubicacion": ubicacionController.text,
                  "jefe_bodega": idJefeActual,
                };

                // Dentro del botón Guardar de _mostrarFormulario:
                try {
                  String bodegaId;
                  if (bodega == null) {
                    final res = await pb
                        .collection('bodegas')
                        .create(body: dataBodega);
                    bodegaId = res.id;
                  } else {
                    await pb
                        .collection('bodegas')
                        .update(bodega.id, body: dataBodega);
                    bodegaId = bodega.id;
                  }

                  // ACTUALIZACIÓN EN LA TABLA CORRECTA SEGÚN TU IMAGEN[cite: 3]
                  await pb
                      .collection('usuarios')
                      .update(idJefeActual!, body: {"bodega_id": bodegaId});

                  Navigator.pop(context);
                  _inicializar();
                } catch (e) {
                  debugPrint("Error al sincronizar: $e");
                }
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
      backgroundColor: const Color(0xFFF4F7FA),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _mostrarFormulario(),
        label: const Text("Nueva Bodega"),
        icon: const Icon(Icons.add),
        backgroundColor: accentBlue,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Administración de Sedes",
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: darkBlue,
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : GridView.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 400,
                            childAspectRatio: 1.5,
                            crossAxisSpacing: 20,
                            mainAxisSpacing: 20,
                          ),
                      itemCount: bodegas.length,
                      itemBuilder: (context, i) {
                        final b = bodegas[i];

                        // CORRECCIÓN ACCESO EXPAND: Al ser Single Relation, no es una lista[cite: 6]
                        // CORRECCIÓN ACCESO EXPAND
                        // Busca esta parte dentro del itemBuilder de tu GridView:
                        final jefeExpand = b.expand['jefe_bodega'];
                        final String nombreDelJefe =
                            (jefeExpand != null && jefeExpand.isNotEmpty)
                            ? jefeExpand.first.data['nombre'] ?? 'Sin nombre'
                            : 'No asignado';

                        return Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Icon(
                                      Icons.location_city,
                                      color: accentBlue,
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.edit, size: 20),
                                      onPressed: () =>
                                          _mostrarFormulario(bodega: b),
                                    ),
                                  ],
                                ),
                                Text(
                                  b.data['nombre_bodega'],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                                Text(
                                  "Ciudad: ${b.data['ciudad']}",
                                  style: const TextStyle(color: Colors.grey),
                                ),
                                const Spacer(),
                                Divider(color: Colors.grey.shade200),
                                Text(
                                  "Responsable: $nombreDelJefe",
                                  style: TextStyle(
                                    color: darkBlue,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
