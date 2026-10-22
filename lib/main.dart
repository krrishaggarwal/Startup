import 'package:flutter/material.dart';

void main() {
  runApp(const BusinessApp());
}

class BusinessApp extends StatelessWidget {
  const BusinessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Business Manager',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5)),
        fontFamily: 'Segoe UI',
      ),
      home: const DashboardPage(),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int selectedIndex = 0;

  final List<String> pages = [
    'Dashboard',
    'Products',
    'Customers',
    'Sales',
    'Purchases',
    'Inventory',
    'Reports',
    'Settings',
  ];

  final List<IconData> pageIcons = [
    Icons.dashboard_rounded,
    Icons.inventory_2_rounded,
    Icons.people_alt_rounded,
    Icons.point_of_sale_rounded,
    Icons.shopping_bag_rounded,
    Icons.warehouse_rounded,
    Icons.bar_chart_rounded,
    Icons.settings_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 230,
            color: const Color(0xFF171B2E),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(22, 28, 12, 32),
                  child: Row(
                    children: [
                      Icon(
                        Icons.bubble_chart_rounded,
                        color: Color(0xFF818CF8),
                        size: 34,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'BusinessPro',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                  child: Text(
                    'WORKSPACE',
                    style: TextStyle(
                      color: Color(0xFF9298B0),
                      fontSize: 11,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: pages.length,
                    itemBuilder: (context, index) {
                      final selected = selectedIndex == index;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          child: ListTile(
                            selected: selected,
                            selectedTileColor: const Color(0xFF343958),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            leading: Icon(
                              pageIcons[index],
                              color: selected
                                  ? const Color(0xFFA5B4FC)
                                  : const Color(0xFFB1B7CA),
                              size: 21,
                            ),
                            title: Text(
                              pages[index],
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFFCFD3E0),
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                            onTap: () {
                              setState(() {
                                selectedIndex = index;
                              });
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(color: Color(0xFF34384D)),
                const ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Color(0xFF6366F1),
                    child: Text('KA', style: TextStyle(color: Colors.white)),
                  ),
                  title: Text(
                    'Your Workspace',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  subtitle: Text(
                    'Administrator',
                    style: TextStyle(color: Color(0xFF9298B0)),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 76,
                  padding: const EdgeInsets.symmetric(horizontal: 30),
                  color: Colors.white,
                  child: Row(
                    children: [
                      Text(
                        pages[selectedIndex],
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF1E2438),
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.notifications_none_rounded,
                        color: Color(0xFF596174),
                        size: 25,
                      ),
                      const SizedBox(width: 22),
                      const CircleAvatar(
                        radius: 17,
                        backgroundColor: Color(0xFFE0E7FF),
                        child: Icon(
                          Icons.person_outline,
                          color: Color(0xFF4F46E5),
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: selectedIndex == 0
                      ? buildDashboard()
                      : Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                pageIcons[selectedIndex],
                                size: 58,
                                color: const Color(0xFF818CF8),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                '${pages[selectedIndex]} page',
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'We will build this feature next.',
                                style: TextStyle(color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget buildDashboard() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Welcome back!',
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E2438),
            ),
          ),
          const SizedBox(height: 7),
          const Text(
            'Here is what is happening in your business today.',
            style: TextStyle(color: Color(0xFF737B90), fontSize: 14),
          ),
          const SizedBox(height: 28),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1000
                  ? 4
                  : constraints.maxWidth >= 600
                  ? 2
                  : 1;

              const spacing = 16.0;
              final cardWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  SizedBox(
                    width: cardWidth,
                    child: statCard(
                      'Total Sales',
                      '₹1,24,500',
                      '+12.5% this month',
                      Icons.currency_rupee_rounded,
                      const Color(0xFF4F46E5),
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: statCard(
                      'Orders',
                      '156',
                      '24 this week',
                      Icons.shopping_cart_outlined,
                      const Color(0xFF0891B2),
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: statCard(
                      'Customers',
                      '89',
                      '8 new customers',
                      Icons.people_outline_rounded,
                      const Color(0xFF059669),
                    ),
                  ),
                  SizedBox(
                    width: cardWidth,
                    child: statCard(
                      'Low Stock',
                      '12 items',
                      'Needs attention',
                      Icons.warning_amber_rounded,
                      const Color(0xFFD97706),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 30),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE9ECF3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Recent Sales',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E2438),
                  ),
                ),
                const SizedBox(height: 20),
                const Divider(height: 1),
                const SizedBox(height: 14),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      const Color(0xFFF8F9FC),
                    ),
                    columns: const [
                      DataColumn(label: Text('Invoice')),
                      DataColumn(label: Text('Customer')),
                      DataColumn(label: Text('Date')),
                      DataColumn(label: Text('Amount')),
                      DataColumn(label: Text('Status')),
                    ],
                    rows: const [
                      DataRow(
                        cells: [
                          DataCell(Text('INV-001')),
                          DataCell(Text('Rahul Traders')),
                          DataCell(Text('22 Oct 2026')),
                          DataCell(Text('₹24,500')),
                          DataCell(Text('Paid')),
                        ],
                      ),
                      DataRow(
                        cells: [
                          DataCell(Text('INV-002')),
                          DataCell(Text('Sharma Stores')),
                          DataCell(Text('21 Oct 2026')),
                          DataCell(Text('₹12,800')),
                          DataCell(Text('Pending')),
                        ],
                      ),
                      DataRow(
                        cells: [
                          DataCell(Text('INV-003')),
                          DataCell(Text('City Distributors')),
                          DataCell(Text('20 Oct 2026')),
                          DataCell(Text('₹8,200')),
                          DataCell(Text('Paid')),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget statCard(
    String title,
    String value,
    String subtitle,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE9ECF3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF737B90),
                    fontSize: 14,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            value,
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1E2438),
            ),
          ),
          const SizedBox(height: 8),
          Text(subtitle, style: TextStyle(color: color, fontSize: 12)),
        ],
      ),
    );
  }
}
