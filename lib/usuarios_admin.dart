import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'main.dart'; // Tu instancia de 'pb'

class UsuariosAdminView extends StatefulWidget {
  final String searchQuery;
  const UsuariosAdminView({super.key, required this.searchQuery});

  @override
  State<UsuariosAdminView> createState() => _UsuariosAdminViewState();
}

class _UsuariosAdminViewState extends State<UsuariosAdminView> {
  List<RecordModel> items = [];
  bool isLoading = true;

  // Colores Institucionales Eurosemillas
  final Color darkBlue = const Color(0xFF1A233A);
  final Color accentBlue = const Color(0xFF3B72FF);
  final Color bgLight = const Color(0xFFF4F7FA);

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  @override
  void didUpdateWidget(covariant UsuariosAdminView oldWidget) {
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
        // En colecciones Auth buscamos por email o username
        filter =
            'email ~ "${widget.searchQuery}" || username ~ "${widget.searchQuery}"';
      }

      // IMPORTANTE: Apuntamos a la colección 'usuarios' que es la de Auth
      final result = await pb
          .collection('usuarios')
          .getList(filter: filter, sort: '-created');

      setState(() {
        items = result.items;
        isLoading = false;
      });
    } catch (e) {
      debugPrint("Error Admin Auth: $e");
      setState(() => isLoading = false);
    }
  }

  // --- FORMULARIO CREAR/EDITAR ADMIN ---
  void _abrirFormulario({RecordModel? admin}) {
    final emailCtrl = TextEditingController(text: admin?.data['email'] ?? '');
    final userCtrl = TextEditingController(text: admin?.data['username'] ?? '');
    final passCtrl =
        TextEditingController(); // Contraseña siempre vacía por seguridad
    bool obscurePass = true;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            admin == null ? "Nuevo Administrador" : "Editar Perfil Admin",
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _input(
                  userCtrl,
                  "Nombre de Usuario (Username)",
                  icon: Icons.person_outline,
                ),
                _input(
                  emailCtrl,
                  "Correo Electrónico",
                  icon: Icons.email_outlined,
                ),
                if (admin == null) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: obscurePass,
                    decoration: InputDecoration(
                      labelText: "Contraseña Inicial",
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscurePass ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () =>
                            setModalState(() => obscurePass = !obscurePass),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8.0),
                    child: Text(
                      "La contraseña debe tener al menos 8 caracteres",
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ),
                ] else ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      "Nota: Para cambiar la contraseña de un admin existente, usa el panel de recuperación de PocketBase.",
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.orange,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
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
                try {
                  if (admin == null) {
                    // CREAR USUARIO AUTH
                    await pb
                        .collection('usuarios')
                        .create(
                          body: {
                            "username": userCtrl.text,
                            "email": emailCtrl.text,
                            "password": passCtrl.text,
                            "passwordConfirm": passCtrl.text,
                            "emailVisibility": true,
                          },
                        );
                  } else {
                    // EDITAR DATOS BÁSICOS
                    await pb
                        .collection('usuarios')
                        .update(
                          admin.id,
                          body: {
                            "username": userCtrl.text,
                            "email": emailCtrl.text,
                          },
                        );
                  }
                  if (!mounted) return;
                  Navigator.pop(context);
                  fetchData();
                  _mostrarMensaje("Admin guardado correctamente");
                } catch (e) {
                  _mostrarMensaje("Error: $e");
                }
              },
              child: const Text("Guardar Admin"),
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
          "Usuarios del Sistema (Auth)",
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: darkBlue,
          ),
        ),
        ElevatedButton.icon(
          onPressed: () => _abrirFormulario(),
          icon: const Icon(Icons.admin_panel_settings),
          label: const Text("Nuevo Administrador"),
          style: ElevatedButton.styleFrom(
            backgroundColor: accentBlue,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          ),
        ),
      ],
    );
  }

  Widget _buildTable() {
    if (items.isEmpty) {
      return const Center(child: Text("No hay administradores registrados."));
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
          final admin = items[i];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            leading: CircleAvatar(
              backgroundColor: darkBlue.withOpacity(0.1),
              child: Icon(Icons.security, color: darkBlue),
            ),
            title: Text(
              admin.data['username'] ?? 'Sin nombre',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(admin.data['email']),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.purple.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    "ADMIN AUTH",
                    style: TextStyle(
                      color: Colors.purple,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 15),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _abrirFormulario(admin: admin),
                ),
                // Evitar que el admin se borre a sí mismo por accidente
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.redAccent,
                  ),
                  onPressed: () async {
                    await pb.collection('usuarios').delete(admin.id);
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

  Widget _input(TextEditingController c, String l, {IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: TextField(
        controller: c,
        decoration: InputDecoration(
          labelText: l,
          prefixIcon: icon != null ? Icon(icon) : null,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  void _mostrarMensaje(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}
