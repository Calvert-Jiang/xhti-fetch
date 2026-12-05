import 'dart:io';

import 'package:flutter/material.dart';

/// 配色跟 XHTI 官网一致：暖白纸面、墨色文字、金色只做点缀、深海军蓝做主按钮喵～
class XColors {
  static const bg = Color(0xFFF7F6F3); // 纸面喵～
  static const bgDeep = Color(0xFFF0EEE8); // 侧栏喵～
  static const panel = Color(0xFFFFFFFF);
  static const panelAlt = Color(0xFFFBFAF7);
  static const input = Color(0xFFFFFFFF);
  static const border = Color(0xFFE3E0D8);
  static const borderStrong = Color(0xFFD3CFC5);
  static const gold = Color(0xFF8A5A12); // 金色文字（够深，白底上看得清）喵～
  static const goldDark = Color(0xFFD9B77E); // 浅金，用于描边和进度条喵～
  static const goldSoft = Color(0xFFF5ECDC);
  static const navy = Color(0xFF16203A);
  static const text = Color(0xFF17181C);
  static const textMuted = Color(0xFF66655F);
  static const dim = Color(0xFF9A988F);
  static const green = Color(0xFF2E7D57);
  static const red = Color(0xFFB4443C);
  static const blue = Color(0xFF2F6FEB);
}

/// 标题用宋体（Windows 没有宋体时退回雅黑）喵～
const serifFamily = 'Songti SC';
const serifFallback = ['STSong', 'Noto Serif SC', 'Source Han Serif SC', 'Microsoft YaHei UI'];
const sansFallback = ['PingFang SC', 'Hiragino Sans GB', 'Microsoft YaHei UI', 'Microsoft YaHei'];

TextStyle serif(double size, {FontWeight weight = FontWeight.w600, Color color = XColors.text}) =>
    TextStyle(
      fontFamily: Platform.isMacOS ? serifFamily : 'Microsoft YaHei UI',
      fontFamilyFallback: serifFallback,
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: .5,
      height: 1.25,
    );

ThemeData buildTheme() {
  const scheme = ColorScheme.light(
    primary: XColors.navy,
    onPrimary: Colors.white,
    secondary: XColors.gold,
    surface: XColors.panel,
    onSurface: XColors.text,
    error: XColors.red,
    outline: XColors.border,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: XColors.bg,
    fontFamilyFallback: sansFallback,
    splashFactory: NoSplash.splashFactory,
    hoverColor: const Color(0x0A17181C),
    highlightColor: const Color(0x0F17181C),
  );
  OutlineInputBorder ob(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c, width: w),
      );
  final btnShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(9));
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: XColors.text, displayColor: XColors.text),
    dividerTheme: const DividerThemeData(color: XColors.border, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: XColors.input,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: ob(XColors.border),
      enabledBorder: ob(XColors.border),
      focusedBorder: ob(XColors.goldDark, 1.4),
      hintStyle: const TextStyle(color: XColors.dim),
      labelStyle: const TextStyle(color: XColors.textMuted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: XColors.navy,
        foregroundColor: Colors.white,
        disabledBackgroundColor: XColors.border,
        shape: btnShape,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: XColors.text,
        side: const BorderSide(color: XColors.borderStrong),
        shape: btnShape,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        textStyle: const TextStyle(fontSize: 13),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: XColors.textMuted,
        shape: btnShape,
        textStyle: const TextStyle(fontSize: 13),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: XColors.textMuted),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: XColors.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titleTextStyle: serif(18),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: XColors.panel,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: const Color(0x33000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: XColors.border),
      ),
      textStyle: const TextStyle(fontSize: 13, color: XColors.text),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: XColors.navy,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      behavior: SnackBarBehavior.floating,
      width: 380,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(color: XColors.navy, borderRadius: BorderRadius.all(Radius.circular(6))),
      textStyle: TextStyle(color: Colors.white, fontSize: 12),
      waitDuration: Duration(milliseconds: 400),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: XColors.goldDark,
      linearTrackColor: Color(0xFFECE8DF),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : XColors.dim),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? XColors.navy : XColors.bgDeep),
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? XColors.navy : XColors.borderStrong),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: XColors.panel,
      side: BorderSide(color: XColors.border),
      labelStyle: TextStyle(fontSize: 12.5, color: XColors.text),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(const Color(0x33000000)),
      radius: const Radius.circular(4),
      thickness: WidgetStateProperty.all(6),
    ),
  );
}

/// 白色卡片喵～
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: XColors.panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: XColors.border),
        ),
        child: child,
      );
}

/// 页面大标题（宋体）喵～
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(40, 44, 40, 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: serif(26)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    Text(subtitle!, style: const TextStyle(color: XColors.textMuted, fontSize: 13)),
                  ],
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

/// 设置里每个分页顶部的说明 + 按钮喵～
class SectionBar extends StatelessWidget {
  const SectionBar({super.key, required this.subtitle, this.trailing});
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(40, 4, 40, 16),
        child: Row(children: [
          Expanded(
            child: subtitle.isEmpty
                ? const SizedBox()
                : Text(subtitle, style: const TextStyle(color: XColors.textMuted, fontSize: 12.5, height: 1.6)),
          ),
          const SizedBox(width: 16),
          ?trailing,
        ]),
      );
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 3)));
}
