import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:intl/intl.dart';
import 'dart:html' as html;
import 'entregas.dart';
import 'entregas_duplicate.dart';
import 'clientes.dart';
import 'usuarios.dart';
import 'asignaciones.dart';
import 'bodegas.dart';
import 'pedidos.dart';

// --- CONFIGURACIÓN GLOBAL ---
// Usamos la IP de tu VPS de Hostinger
final pb = PocketBase(
  'https://srv1144174.hstgr.cloud',
  authStore: AsyncAuthStore(
    save: (String data) async => html.window.localStorage['pb_auth'] = data,
    initial: html.window.localStorage['pb_auth'],
  ),
);

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Verificamos si hay un token válido guardado en el navegador
    final bool estaAutenticado = pb.authStore.isValid;

    return MaterialApp(
      title: 'Panel Administrativo Entregas 🚛',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF2563EB),
      ),
      // Si está autenticado, va directo al Dashboard, sino al Login
      home: estaAutenticado ? const AdminDashboard() : const LoginPage(),
    );
  }
}

// --- VISTA DE LOGIN ---
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailController = TextEditingController();
  final _passController = TextEditingController();
  bool _loading = false;

  Future<void> _login() async {
    setState(() => _loading = true);
    try {
      // Autenticación contra la tabla 'usuarios'
      final authData = await pb
          .collection('usuarios')
          .authWithPassword(
            _emailController.text.trim(),
            _passController.text.trim(),
          );

      // BLOQUEO PARA CONDUCTORES: Si el rol es conductor, no entra
      final String rol = authData.record.data['rol'] ?? '';
      if (rol == 'conductor') {
        pb.authStore.clear();
        _mostrarError(
          "Acceso denegado: Los conductores no tienen acceso a este panel.",
        );
        return;
      }

      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const AdminDashboard()),
        );
      }
    } catch (e) {
      _mostrarError("Error de acceso.");
    } finally {
      setState(() => _loading = false);
    }
  }

  void _mostrarError(String m) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.red));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1E293B),
      body: Center(
        child: Container(
          width: 400,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_person, size: 60, color: Color(0xFF2563EB)),
              const SizedBox(height: 20),
              const Text(
                "INICIO DE SESIÓN",
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 30),
              TextField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 15),
              TextField(
                controller: _passController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Contraseña',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 30),
              _loading
                  ? const CircularProgressIndicator()
                  : ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 50),
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _login,
                      child: const Text("INGRESAR"),
                    ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (pb.authStore.isValid) {
      // Verificación extra por si quedó una sesión de conductor abierta
      final String rol = pb.authStore.model?.data['rol'] ?? '';
      if (rol == 'conductor') {
        pb.authStore.clear();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const AdminDashboard()),
          );
        });
      }
    }
  }
}

// --- CLASE DASHBOARD ---
class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late String userRol;
  String selectedMenu = '';
  DateTimeRange selectedRange = DateTimeRange(
    start: DateTime.now(),
    end: DateTime.now(),
  );
  String searchQuery = "";
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Leemos el rol desde el authStore de la tabla 'usuarios'
    userRol = pb.authStore.model?.data['rol'] ?? 'jefe_bodega';

    // BLOQUEO DE SEGURIDAD: Si un conductor llegara aquí por error, lo expulsamos
    if (userRol == 'conductor') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        pb.authStore.clear();
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const LoginPage()),
        );
      });
    }

    // Si es jefe_bodega, la única opción inicial es Asignaciones
    selectedMenu = (userRol == 'admin' || userRol == 'superadmin')
        ? 'Entregas'
        : 'Asignaciones';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          _sidebar(), // Menú lateral
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  _header(), // Título y Selector de Fecha
                  const SizedBox(height: 15),
                  _searchBar(), // Buscador
                  const SizedBox(height: 10),
                  Expanded(child: _getContent()), // AQUÍ SE CARGAN LAS HOJAS
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Esta función decide qué hoja mostrar
  Widget _getContent() {
    // Doble verificación: Si es jefe de bodega solo permitimos Asignaciones
    if (userRol == 'jefe_bodega' && selectedMenu != 'Asignaciones') {
      return AsignacionesView(searchQuery: searchQuery);
    }

    switch (selectedMenu) {
      case 'Entregas':
        return EntregasView(
          fechaInicio: selectedRange.start,
          fechaFin: selectedRange.end,
          searchQuery: searchQuery,
        );
      case 'entregas_duplicate':
        return EntregasDuplicateView(
          fechaInicio: selectedRange.start,
          fechaFin: selectedRange.end,
          searchQuery: searchQuery,
        );
      case 'Clientes':
        return ClientesView(searchQuery: searchQuery);
      case 'Usuarios':
        return UsuariosView(searchQuery: searchQuery);
      case 'Asignaciones':
        return AsignacionesView(searchQuery: searchQuery);
      case 'Bodegas':
        return BodegasView(searchQuery: searchQuery);
      case 'Pedidos':
        return PedidosCRUDView(searchQuery: searchQuery);
      default:
        return const Center(child: Text("Seleccione una opción del menú"));
    }
  }

  List<Widget> _buildMenuByRole(String rol) {
    switch (rol) {
      case 'superadmin':
        return [
          _menuTile("entregas_duplicate", Icons.security),
          _menuTile("Usuarios", Icons.people),
          _menuTile("Entregas", Icons.analytics),
          _menuTile("Bodegas", Icons.add_box),
          _menuTile("Pedidos", Icons.store),
          _menuTile("asignaciones", Icons.store),
        ];
      case 'admin':
        return [
          _menuTile("Usuarios", Icons.people),
          _menuTile("Bodegas", Icons.add_box),
          _menuTile("Pedidos", Icons.store),
          _menuTile("Entregas", Icons.analytics),
        ];
      case 'jefe_bodega':
        return [_menuTile("asignaciones", Icons.store)];
      default:
        return [_menuTile("Perfil", Icons.person)];
    }
  }

  Widget _sidebar() {
    return Container(
      width: 250,
      color: const Color(0xFF1E293B),
      child: Column(
        children: [
          const DrawerHeader(
            child: Center(
              child: Text(
                "PANEL ADMINISTRATIVO",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),

          ..._buildMenuByRole(userRol),

          const Spacer(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: const Text("Salir", style: TextStyle(color: Colors.white)),
            onTap: () {
              pb.authStore.clear();
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginPage()),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _menuTile(String title, IconData icon) => ListTile(
    leading: Icon(
      icon,
      color: selectedMenu == title ? Colors.blue : Colors.white70,
    ),
    title: Text(
      title,
      style: TextStyle(
        color: selectedMenu == title ? Colors.blue : Colors.white,
      ),
    ),
    onTap: () => setState(() {
      selectedMenu = title;
      searchQuery = "";
      _searchController.clear();
    }),
  );

  Widget _header() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          selectedMenu,
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
        ),
        if (selectedMenu == 'Entregas' || selectedMenu == 'entregas_duplicate')
          ElevatedButton.icon(
            onPressed: () async {
              final DateTimeRange? picked = await showDateRangePicker(
                context: context,
                initialDateRange: selectedRange,
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
                builder: (context, child) {
                  return Theme(
                    data: Theme.of(context).copyWith(
                      colorScheme: const ColorScheme.light(
                        primary: Color(0xFF2563EB),
                      ),
                    ),
                    child: child!,
                  );
                },
              );
              if (picked != null) {
                setState(() => selectedRange = picked);
              }
            },
            icon: const Icon(Icons.calendar_month),
            label: Text(
              "Rango: ${DateFormat('dd/MM/yy').format(selectedRange.start)} - ${DateFormat('dd/MM/yy').format(selectedRange.end)}",
            ),
          ),
      ],
    );
  }

  Widget _searchBar() {
    return TextField(
      controller: _searchController,
      decoration: InputDecoration(
        hintText: "Buscar en $selectedMenu...",
        prefixIcon: const Icon(Icons.search),
        border: const OutlineInputBorder(),
      ),
      onChanged: (val) => setState(() => searchQuery = val),
    );
  }
}
