import 'package:flutter/material.dart';
import 'screens/home_screen.dart';

void main() {
  runApp(const MiniRacerApp());
}

class MiniRacerApp extends StatelessWidget {
  const MiniRacerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mini Racer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D0D0D),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF7C3AED),
          secondary: Color(0xFFA78BFA),
          surface: Color(0xFF141414),
        ),
        textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Peyda'),
      ),
      home: const HomeScreen(),
    );
  }
}
