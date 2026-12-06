import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models/chat_session.dart';
import '../data/models/chat_turn.dart';
import '../services/chat_history_db.dart';
import '../theme/app_theme.dart';

/// 导入对话的只读查看页。
///
/// 导入记录没有本地模型文件，不能直接继续对话；这里按轮次展示原始内容，
/// 用户可在「我的模型」选一个模型重新开始。
class ImportedChatPage extends StatefulWidget {
  const ImportedChatPage({super.key, required this.session});

  final ChatSession session;

  @override
  State<ImportedChatPage> createState() => _ImportedChatPageState();
}

class _ImportedChatPageState extends State<ImportedChatPage> {
  List<ChatTurn>? _turns;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final turns =
        await ChatHistoryDatabase.instance.turnsForModel(widget.session.id);
    if (!mounted) return;
    setState(() => _turns = turns);
  }

  @override
  Widget build(BuildContext context) {
    final turns = _turns;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.session.modelName.isEmpty
              ? '导入的对话'
              : widget.session.modelName,
          style: const TextStyle(fontSize: 16),
        ),
      ),
      body: turns == null
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: turns.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return _notice();
                final turn = turns[index - 1];
                return _TurnBubble(turn: turn);
              },
            ),
    );
  }

  Widget _notice() {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 15, color: AppColors.textTertiary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '这是导入的对话记录（只读）。要基于它继续聊，请在「我的模型」里选择模型新建对话。'
                  .tr,
              style: const TextStyle(
                color: AppColors.textTertiary,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TurnBubble extends StatelessWidget {
  const _TurnBubble({required this.turn});

  final ChatTurn turn;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (turn.userContent.trim().isNotEmpty)
          _bubble(
            text: turn.userContent,
            isUser: true,
          ),
        if (turn.assistantContent.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          _bubble(
            text: turn.assistantContent,
            isUser: false,
          ),
        ],
        const SizedBox(height: 14),
      ],
    );
  }

  Widget _bubble({required String text, required bool isUser}) {
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 620),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: isUser ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isUser ? AppColors.accent.withValues(alpha: 0.4) : AppColors.border,
          ),
        ),
        child: SelectableText(
          text,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13,
            height: 1.55,
          ),
        ),
      ),
    );
  }
}
