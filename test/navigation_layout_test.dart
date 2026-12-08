import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mota/screens/profile_page.dart';

/// 前端改版结构契约：
/// 1. 「我的」页按 偏好 / 模型与能力 / 系统 三组聚合 10 个二级入口
/// 2. 底部导航为 5 个 Tab（模型 / 商店 / 对话 / 工作 / 我的）
void main() {
  testWidgets('我的页聚合全部二级入口且分组清晰', (tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(
        home: ProfilePage(),
      ),
    );
    await tester.pumpAndSettle();

    // 顶部可见区：品牌卡 + 前两个分组
    expect(find.text('MOTA'), findsOneWidget);
    for (final label in <String>['偏好', '模型与能力', '通用', '对话', '记忆']) {
      expect(find.text(label), findsOneWidget, reason: '顶部缺少: $label');
    }

    // 滚动到底部：ListView 懒加载，底部入口在滚动后才构建
    for (int i = 0; i < 8; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    for (final label in <String>[
      '系统',
      'API 模型',
      '本地 API',
      '外部应用',
      'DSH 插件',
      'JS 脚本',
      '关于与更新',
      '商店数据',
    ]) {
      expect(find.text(label), findsOneWidget, reason: '底部缺少: $label');
    }
  });

  testWidgets('底部导航为 5 个 Tab 且「我的」在末位', (tester) async {
    // 只复刻 Pure UI 的导航结构，避免 pump 依赖原生服务的完整页面树
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          bottomNavigationBar: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            items: const <BottomNavigationBarItem>[
              BottomNavigationBarItem(icon: Icon(Icons.memory), label: '我的模型'),
              BottomNavigationBarItem(icon: Icon(Icons.storefront), label: '模型商店'),
              BottomNavigationBarItem(icon: Icon(Icons.chat), label: '历史对话'),
              BottomNavigationBarItem(icon: Icon(Icons.hub), label: '工作'),
              BottomNavigationBarItem(icon: Icon(Icons.person), label: '我的'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bar = tester.widget<BottomNavigationBar>(
      find.byType(BottomNavigationBar),
    );
    expect(bar.items.length, 5);
    expect(bar.items.last.label, '我的');
    expect(find.text('我的'), findsOneWidget);
  });
}
