import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:file_picker/file_picker.dart';
import 'package:csv/csv.dart';
import 'package:http/http.dart' as http;
import 'main.dart'; // Instancia global de 'pb'

class UsuariosView extends StatefulWidget {
  final String searchQuery;
  const UsuariosView({super.key, required this.searchQuery});

  @override
  State<UsuariosView> createState() => _UsuariosViewState();
}

class _UsuariosViewState extends State<UsuariosView> {
  List<RecordModel> items = [];
  bool isLoading = true;

  // Colores Institucionales
  final Color darkBlue = const Color(0xFF1A233A);
  final Color accentBlue = const Color(0xFF3B72FF);
  final Color bgLight = const Color(0xFFF4F7FA);

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  @override
  void didUpdateWidget(covariant UsuariosView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searchQuery != widget.searchQuery) {
      fetchData();
    }
  }

  Future<void> fetchData() async {
    setState(() => isLoading = true);
    try {
      String filter = "";
      if (widget.searchQuery.isNotEmpty) {
        filter =
            'nombre ~ "${widget.searchQuery}" || cedula ~ "${widget.searchQuery}" || placa ~ "${widget.searchQuery}"';
      }

      final result = await pb
          .collection('usuarios_aplicacion')
          .getList(filter: filter, sort: '-created');

      setState(() {
        items = result.items;
        isLoading = false;
      });
    } catch (e) {
      setState(() => isLoading = false);
    }
  }

  // --- LOGICA TRACCAR ---
  Future<void> _registrarEnTraccar(
    String nombre,
    String cedula,
    String placa,
  ) async {
    try {
      final auth =
          'Basic ${base64Encode(utf8.encode('drjuanpacas@gmail.com:5ab1dur1A+'))}';
      await http.post(
        Uri.parse('https://localizar.ddns.net/api/devices'),
        headers: {'Content-Type': 'application/json', 'Authorization': auth},
        body: jsonEncode({'name': '$nombre ($placa)', 'uniqueId': cedula}),
      );
    } catch (e) {
      debugPrint("Error Traccar: $e");
    }
  }

  // --- IMPORTACIÓN Y PLANTILLA ---
  void _descargarPlantilla() {
    List<List<String>> csvData = [
      ["cedula", "nombre", "placa", "rol"],
      ["12345678", "Pedro Perez", "ABC-123", "conductor"],
    ];
    String csv = const ListToCsvConverter().convert(csvData);
    final bytes = utf8.encode(csv);
    final blob = html.Blob([bytes]);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute("download", "plantilla_usuarios.csv")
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
      int creados = 0;
      for (var i = 1; i < rows.length; i++) {
        final rol = rows[i][3].toString().toLowerCase().trim();
        final body = {
          "cedula": rows[i][0].toString(),
          "nombre": rows[i][1].toString(),
          "placa": rows[i][2].toString(),
          "rol": rol,
        };
        await pb.collection('usuarios_aplicacion').create(body: body);
        if (rol == 'conductor') {
          await _registrarEnTraccar(
            body["nombre"]!,
            body["cedula"]!,
            body["placa"]!,
          );
        }
        creados++;
      }
      _mostrarMensaje("Se procesaron $creados usuarios.");
      fetchData();
    } catch (e) {
      _mostrarMensaje("Error: $e");
    } finally {
      setState(() => isLoading = false);
    }
  }

  // --- FORMULARIO CREAR/EDITAR ---
  void _abrirFormulario({RecordModel? usuario}) {
    // Al pasar 'usuario', los controladores se llenan con los datos existentes
    final cedulaCtrl = TextEditingController(
      text: usuario?.data['cedula']?.toString() ?? '',
    );
    final nombreCtrl = TextEditingController(
      text: usuario?.data['nombre']?.toString() ?? '',
    );
    final placaCtrl = TextEditingController(
      text: usuario?.data['placa']?.toString() ?? '',
    );
    String selRol = usuario?.data['rol']?.toString() ?? 'conductor';

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(usuario == null ? "Nuevo Usuario" : "Editar Usuario"),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _input(cedulaCtrl, "Cédula / ID Único"),
                _input(nombreCtrl, "Nombre Completo"),
                _input(placaCtrl, "Placa Vehículo"),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selRol,
                  decoration: const InputDecoration(
                    labelText: "Rol",
                    border: OutlineInputBorder(),
                  ),
                  items: ['admin', 'conductor', 'supervisor']
                      .map(
                        (r) => DropdownMenuItem(
                          value: r,
                          child: Text(r.toUpperCase()),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setModalState(() => selRol = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cerrar"),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: darkBlue,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final body = {
                  "cedula": cedulaCtrl.text,
                  "nombre": nombreCtrl.text,
                  "placa": placaCtrl.text,
                  "rol": selRol,
                };

                try {
                  if (usuario == null) {
                    // Si es nuevo: CREATE
                    await pb
                        .collection('usuarios_aplicacion')
                        .create(body: body);
                    if (selRol == 'conductor') {
                      await _registrarEnTraccar(
                        nombreCtrl.text,
                        cedulaCtrl.text,
                        placaCtrl.text,
                      );
                    }
                  } else {
                    // Si ya existe: UPDATE usando el ID del usuario pasado
                    await pb
                        .collection('usuarios_aplicacion')
                        .update(usuario.id, body: body);
                  }

                  if (!mounted) return;
                  Navigator.pop(context);
                  fetchData(); // Refresca la lista para ver los cambios
                } catch (e) {
                  _mostrarMensaje("Error: $e");
                }
              },
              child: const Text("Guardar Cambios"),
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
          "Gestión de Usuarios",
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
              icon: const Icon(Icons.person_add),
              label: const Text("Nuevo Usuario"),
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
              icon: const Icon(Icons.group_add),
              label: const Text("Importar CSV"),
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
              tooltip: "Descargar Plantilla",
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTable() {
    if (items.isEmpty) {
      return const Center(child: Text("No se encontraron usuarios."));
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
          final user = items[i]; // Definimos el usuario de esta fila
          final String rol = user.data['rol'] ?? 'conductor';

          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            leading: CircleAvatar(
              backgroundColor: _getRolColor(rol).withOpacity(0.1),
              child: Icon(Icons.person, color: _getRolColor(rol)),
            ),
            title: Text(
              user.data['nombre'],
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              "CC: ${user.data['cedula']} | Placa: ${user.data['placa']}",
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _rolChip(rol),
                const SizedBox(width: 15),
                // ESTE ES EL BOTÓN QUE DEBE TENER EL USUARIO ASIGNADO
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () =>
                      _abrirFormulario(usuario: user), // <--- IMPORTANTE
                ),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.redAccent,
                  ),
                  onPressed: () async {
                    await pb.collection('usuarios_aplicacion').delete(user.id);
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

  Widget _rolChip(String rol) {
    Color c = _getRolColor(rol);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        rol.toUpperCase(),
        style: TextStyle(color: c, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }

  Color _getRolColor(String rol) {
    if (rol == 'admin') return Colors.red;
    if (rol == 'conductor') return Colors.green;
    if (rol == 'supervisor') return Colors.blue;
    return Colors.grey;
  }

  Widget _input(TextEditingController c, String l) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: c,
        decoration: InputDecoration(
          labelText: l,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  void _mostrarMensaje(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}
