import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

// Configuración de tu PocketBase (Cámbialo por tu IP o Dominio del VPS)
final pb = PocketBase('http://srv1144174.hstgr.cloud:8090');

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  _AdminDashboardState createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  String selectedMenu = 'Entregas';
  String userRole = pb.authStore.model?.data['role'] ?? 'viewer';
  List<RecordModel> items = [];
  bool isLoading = true;

  @override
  void initState() {
    super.initState();
    fetchData();
  }

  // Cargar datos según el menú seleccionado
  Future<void> fetchData() async {
    setState(() => isLoading = true);
    try {
      final collection = selectedMenu.toLowerCase();
      // Ejemplo: expandimos 'cliente' si estamos en entregas
      final result = await pb
          .collection(collection)
          .getList(page: 1, perPage: 50, expand: 'cliente');
      setState(() {
        items = result.items;
        isLoading = false;
      });
    } catch (e) {
      debugPrint("Error cargando $selectedMenu: $e");
      setState(() => isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          // --- SIDEBAR (Barra Lateral) ---
          Container(
            width: 250,
            color: const Color(0xFF1E293B), // Slate-800 de Tailwind
            child: Column(
              children: [
                const DrawerHeader(
                  child: Center(
                    child: Text(
                      "PANEL ADMIN",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                _menuItem(Icons.local_shipping, "Entregas"),
                _menuItem(Icons.people, "Clientes"),
                if (userRole == 'admin' || userRole == 'superadmin')
                  _menuItem(Icons.admin_panel_settings, "Usuarios"),
                const Spacer(),
                ListTile(
                  leading: const Icon(Icons.logout, color: Colors.redAccent),
                  title: const Text(
                    "Cerrar Sesión",
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    pb.authStore.clear();
                    Navigator.pushReplacementNamed(context, '/login');
                  },
                ),
              ],
            ),
          ),

          // --- CONTENIDO PRINCIPAL ---
          Expanded(
            child: Container(
              color: const Color(0xFFF1F5F9), // Slate-100 de Tailwind
              padding: const EdgeInsets.all(32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  headerSection(),
                  const SizedBox(height: 30),
                  Expanded(child: dataTableSection()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Widget para los items del menú lateral
  Widget _menuItem(IconData icon, String title) {
    bool isSelected = selectedMenu == title;
    return ListTile(
      leading: Icon(
        icon,
        color: isSelected ? Colors.blueAccent : Colors.white70,
      ),
      title: Text(
        title,
        style: TextStyle(
          color: isSelected ? Colors.white : Colors.white70,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      tileColor: isSelected
          ? Colors.blueAccent.withOpacity(0.1)
          : Colors.transparent,
      onTap: () {
        setState(() => selectedMenu = title);
        fetchData();
      },
    );
  }

  Widget headerSection() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          selectedMenu,
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        if (userRole != 'viewer') // Solo Admin y Digitador ven este botón
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueAccent,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            ),
            onPressed: () => _mostrarFormulario(),
            icon: const Icon(Icons.add, color: Colors.white),
            label: const Text(
              "Nuevo Registro",
              style: TextStyle(color: Colors.white),
            ),
          ),
      ],
    );
  }

  Widget dataTableSection() {
    if (isLoading) return const Center(child: CircularProgressIndicator());

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10),
        ],
      ),
      child: SingleChildScrollView(
        child: DataTable(
          columns: const [
            DataColumn(label: Text('ID')),
            DataColumn(label: Text('Detalle')),
            DataColumn(label: Text('Acciones')),
          ],
          rows: items.map((item) {
            return DataRow(
              cells: [
                DataCell(Text(item.id)),
                DataCell(
                  Text(
                    item.data['nombre'] ??
                        item.data['cliente_id'] ??
                        'Sin datos',
                  ),
                ),
                DataCell(
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit, color: Colors.blue),
                        onPressed: () {},
                      ),
                      if (userRole == 'admin' ||
                          userRole == 'admin') // Solo el admin puede borrar
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () {},
                        ),
                    ],
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  void _mostrarFormulario() {
    // Aquí abrirías un Dialog con el formulario de Clientes o Entregas
    print("Abriendo formulario para $selectedMenu");
  }
}
