// The iPhone Duo's two displays report the status bar as a right-edge rail:
// no top inset at all, 84pt on the right. Chrome keeps a little air off the
// glass, a bar inset is cleared on its own side only (never mirrored), and
// 对话详情 stops short of the rail instead of drawing under it.
//
//   flutter test test/shell/adaptive/duo_insets_test.dart

import 'package:dsh_app/state/adaptive_layout_state.dart';
import 'package:dsh_app/state/agents_state.dart';
import 'package:dsh_app/ui/agents/header_agents.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/model_sheet.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:dsh_app/ui/session/session_detail_page.dart';
import 'package:dsh_app/ui/shell/page_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../chat/support/harness.dart';
import 'support.dart';

const railWidth = 84.0;
const gestureBar = 34.0;

/// A Duo window: [size], the rail on the right, no top inset.
void _duoWindow(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  final pad = FakeViewPadding(right: railWidth * 2, bottom: gestureBar * 2);
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a page clears the rail on its own side only', (tester) async {
    _duoWindow(tester, const Size(466, 678));
    await tester.pumpWidget(
      testApp(
        AppPage.list(
          title: '远程主机',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(key: const ValueKey('card'), height: 120),
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    final card = tester.getRect(find.byKey(const ValueKey('card')));
    // Left: the page's own 16, not a mirrored 84.
    expect(card.left, 16);
    expect(card.width, 466 - railWidth - 32);
    // The bar's keys stay on the window's 12, inside the rail on the right.
    expect(tester.getRect(find.byTooltip('返回')).left, 12);
  });

  testWidgets('folded Duo places the menu at the top left', (tester) async {
    _duoWindow(tester, const Size(466, 678));
    await tester.pumpWidget(homeApp());
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byKey(const ValueKey('rail-menu')), findsNothing);
    final menu = tester.getRect(find.byKey(const ValueKey('chat-menu')));
    expect(menu.left, 12);
    expect(menu.top, 16);
    final call = tester.getRect(find.byKey(const ValueKey('corner-call')));
    expect(call.left, greaterThanOrEqualTo(466 - railWidth));
    expect(call.bottom, greaterThan(678 - railWidth));
    // The chat keeps clear of the rail.
    expect(tester.getRect(find.byType(ChatScreen)).right, lessThanOrEqualTo(466));
  });

  testWidgets('folded Duo puts the model above and members in the corner', (tester) async {
    _duoWindow(tester, const Size(466, 678));
    await tester.pumpWidget(
      testApp(
        HomeShell(chatBuilder: (openDrawer) => ChatScreen(onOpenDrawer: openDrawer, backdrop: false)),
        overrides: [
          ...homeOverrides(),
          headerAgentsProvider('s1').overrideWith((ref) => const HeaderAgents(children: 1)),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final model = tester.getRect(find.byType(ModelChip));
    final members = tester.getRect(find.byType(HeaderAgentsKey));
    expect(model.right, 466 - railWidth - 12);
    expect(model.top, lessThan(70));
    expect(members.left, greaterThanOrEqualTo(466 - railWidth));
    expect(members.bottom, 678 - gestureBar - 12);
    expect(members.size, const Size.square(44));
  });

  testWidgets('the unfolded detail sheet stays inside the usable window', (tester) async {
    _duoWindow(tester, const Size(669, 951));
    await tester.pumpWidget(homeApp());
    await tester.pump(const Duration(milliseconds: 600));

    SessionDetailPage.open(tester.element(find.byType(ChatScreen)), 's1');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final sheet = tester.getRect(find.byKey(const ValueKey('detail-sheet')));
    expect(sheet.left, 0);
    expect(sheet.right, 669 - railWidth);
  });

  testWidgets('对话详情 stands clear of the rail', (tester) async {
    _duoWindow(tester, const Size(951, 669));
    await tester.pumpWidget(homeApp(prefs: const LayoutPrefs(loaded: true, panelOpen: true)));
    await tester.pump(const Duration(milliseconds: 600));

    final panel = find.byKey(const ValueKey('adaptive-panel-hairline'));
    expect(panel, findsOneWidget);
    // The panel's left edge plus its width stays left of the rail.
    expect(tester.getRect(panel).left + 360, lessThanOrEqualTo(951 - railWidth));
  });
}
