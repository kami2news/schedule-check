import 'package:flutter/widgets.dart';

/// これ以上の幅なら「サイドバー + カレンダー + To Do」の3ペイン表示
const double kWideBreakpoint = 1100;

/// これ以上の幅なら編集画面をダイアログで開く
const double kDialogBreakpoint = 700;

bool isWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kWideBreakpoint;

bool useDialog(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kDialogBreakpoint;

/// 広い画面の上部バーの高さ
const double kTopBarHeight = 48;

/// 広い画面で、右の端に開く入力の画面の幅（To Do の列の上に重なる）
const double kSideWidth = 400;
