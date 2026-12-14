part of 'studio_view_model.dart';

/// 看眼前工作流的全部节点(没有内容的标签)。
const readWorkflowTag = 'read-workflow';

/// 按词找这台 ComfyUI 装了的节点。
const findNodesTag = 'find-nodes';

/// 提一份工作流的改动(JSON 数组,写法见 [applyFlowOps])。
const editWorkflowTag = 'edit-workflow';

/// 一次最多找几组、每组列几种节点。
const _maxNodeQueries = 4, _maxNodeHits = 6;

/// Agent 改工作流(2026-12-14 用户要求,实验性功能「编辑工作流」开着才有):
/// 先看工作流、找节点(工具循环),再写一份改动;程序照节点资料试做一遍,不成的把原因交回让它改,
/// 成的在回复里画成卡片列出要改哪几处(`FlowEditCard`),用户点同意才换上,能撤销。
// ponytail: 只有工作台的主对话能改;撤销只管这次运行里、改完没再动过的。
extension StudioFlowEdit on StudioViewModel {
  bool get flowEditOn =>
      config.config.flowEditor &&
      !layoutOnly &&
      !mangaOnly &&
      config.config.comfy.flow != null;

  /// 教 Agent 怎么改;没开时是空串。
  String get flowEditGuide {
    if (!flowEditOn) return '';
    // 趁现在把节点资料读进来,回复说完要核对改动。
    unawaited(comfy.nodeSpecs());
    final last = _messages
        .where((m) => !m.fromUser && m.flowEdit != null)
        .lastOrNull
        ?.flowEdit;
    return '【改工作流】眼前的 ComfyUI 工作流是「${comfy.workflowName}」。用户要改工作流本身'
        '(加高清放大、加 ControlNet、换采样方式、接上或去掉某个节点)时由你来改;'
        '只改步数、尺寸这些参数还是用 <$comfySetTag>。\n'
        '1. 先写 <$readWorkflowTag></$readWorkflowTag> 看现在有哪些节点、怎么接的;\n'
        '2. 要加节点时写 <$findNodesTag>关键词</$findNodesTag>(英文,一组一个标签,最多 $_maxNodeQueries 组),'
        '看这台 ComfyUI 装了哪些、输入输出叫什么。只能用查到的节点和选项,不要凭记忆写;\n'
        '3. 看清楚了再写改动,一条回复一个标签,里面是 JSON 数组:\n'
        '<$editWorkflowTag>[\n'
        '{"op":"add","id":"up","type":"节点类型","inputs":{"能填的项":值,"要接线的项":["来源节点编号",第几个输出]}},\n'
        '{"op":"set","node":"10","inputs":{"images":["up",0]}},\n'
        '{"op":"remove","node":"12"},\n'
        '{"op":"bypass","node":"7","on":true}\n'
        ']</$editWorkflowTag>\n'
        'add 的 id 自己起,后面用它指新节点;set 的值写 null 是断开;remove 会把前后按类型接上;'
        '新节点必须接的线都要接,最后要连到存图的节点上。只改用户要的地方,别的不动。\n'
        '查资料的标签和改动不要写在同一条回复里。程序会把改动列给用户看,他点「同意修改」才生效,'
        '所以用一两句话说清打算怎么改、为什么,不要说已经改好了,这条回复也不写出图标签。'
        '${switch (last?.state) {
          flowEditDone => '\n上一份改动用户同意了,已经生效。',
          flowEditNo => '\n上一份改动用户没同意,工作流没变。',
          flowEditBack => '\n上一份改动用户撤销了,工作流回到了改之前。',
          flowEditAsk => '\n上一份改动用户还没点同意,工作流还没变。',
          _ => '',
        }}';
  }

  FlowDoc? _flowDoc(String id) {
    final flow = config.config.comfy.flows.where((f) => f.id == id).firstOrNull;
    return flow == null ? null : FlowDoc.parse(flow.text, specs: comfy.specs);
  }

  /// 回复里要看的、要找的、没通过的改动,拼成交还给模型的话;都没有是 null。
  ({String text, String note})? _flowTools(String prose) {
    if (!flowEditOn) return null;
    final look = splitPeek(prose, readWorkflowTag).asked;
    final finds = splitToolTag(
      prose,
      findNodesTag,
    ).queries.take(_maxNodeQueries).toList();
    final edit = splitToolTag(prose, editWorkflowTag).queries.lastOrNull;
    // 一边查一边写改动的,改动不算:查到的东西它还没看到。
    final wrong = edit == null || look || finds.isNotEmpty
        ? const <String>[]
        : _tryFlowEdit(edit).problems;
    if (!look && finds.isEmpty && wrong.isEmpty) return null;
    final doc = look ? _flowDoc(comfy.flowId) : null;
    var found = 0;
    final nodes = [
      for (final q in finds)
        if (searchNodes(comfy.specs, q, limit: _maxNodeHits)
            case final hits) ...[
          if ((found += hits.length) >= 0) '「$q」:',
          if (comfy.specs.isEmpty)
            '还没有节点资料,要用户先连上一次 ComfyUI'
          else
            hits.isEmpty ? '没找到,换个词试试' : describeNodes(hits),
        ],
    ];
    return (
      text: [
        if (look)
          '【眼前的工作流】「${comfy.workflowName}」,一行一个节点:#编号 类型:输入 → 输出\n'
              '${doc == null ? '读不出来' : describeFlow(doc)}',
        if (nodes.isNotEmpty) '【找到的节点】\n${nodes.join('\n')}',
        if (wrong.isNotEmpty)
          '【改动没通过】程序照这台 ComfyUI 核对过,下面这些不对,工作流还没动。'
              '改好后重新写一份完整的 <$editWorkflowTag>:\n'
              '${wrong.map((w) => '- $w').join('\n')}',
      ].join('\n\n'),
      note: [
        if (look) tr('看了工作流'),
        if (nodes.isNotEmpty) tr('找了节点 · {0} 种', [found]),
        if (wrong.isNotEmpty) tr('改动有 {0} 处不对,让它重写', [wrong.length]),
      ].join(' · '),
    );
  }

  /// 在一份副本上试做 [text] 里的改动。
  FlowEditResult _tryFlowEdit(String text) {
    final ops = parseFlowOps(text);
    if (ops == null) {
      return (changes: const [], problems: const ['里面要是 JSON 数组,一处改动一个对象']);
    }
    final doc = _flowDoc(comfy.flowId);
    if (doc == null) return (changes: const [], problems: const ['工作流读不出来']);
    return applyFlowOps(doc, ops);
  }

  /// 回复正常结束:通过了的改动记在这条回复上,画成卡片等用户点头。
  void _deliverFlowEdit() {
    if (!flowEditOn) return;
    final edit = splitToolTag(
      splitNewSkill(_messages.last.text).prose,
      editWorkflowTag,
    ).queries.lastOrNull;
    if (edit == null) return;
    final tried = _tryFlowEdit(edit);
    if (tried.problems.isNotEmpty) {
      // 让它重写了几轮还是不对(工具循环用完了)。
      return _noteOn(
        _updateAt(_messages.last.time),
        tr('工作流没改成:{0}', [tried.problems.first]),
      );
    }
    _updateReply(
      (m) => m.copyWith(
        flowEdit: (
          flow: comfy.flowId,
          changes: tried.changes,
          state: flowEditAsk,
        ),
      ),
    );
  }

  /// 用户点了「同意修改」:照回复里写的改真的那份。改不成返回原因。
  String? acceptFlowEdit(ChatMessage reply) {
    final note = reply.flowEdit;
    final text = splitToolTag(
      splitNewSkill(reply.text).prose,
      editWorkflowTag,
    ).queries.lastOrNull;
    final ops = text == null ? null : parseFlowOps(text);
    if (note == null || ops == null) return tr('这份改动读不出来了');
    final flow = config.config.comfy.flows
        .where((f) => f.id == note.flow)
        .firstOrNull;
    final doc = _flowDoc(note.flow);
    if (flow == null || doc == null) return tr('这个工作流已经删掉了');
    final done = applyFlowOps(doc, ops);
    if (done.problems.isNotEmpty) {
      return tr('工作流后来变过,照这份改不成:{0}', [done.problems.first]);
    }
    final problem = comfy.putCanvas(note.flow, doc.text);
    if (problem != null) return problem;
    _flowUndo[reply.time] = (before: flow.text, after: doc.text);
    _setFlowEdit(reply, flowEditDone);
    return null;
  }

  void rejectFlowEdit(ChatMessage reply) => _setFlowEdit(reply, flowEditNo);

  /// 这份改动还撤得回来吗(这次运行里改的,改完没再动过)。
  bool canUndoFlowEdit(ChatMessage reply) {
    final kept = _flowUndo[reply.time];
    return kept != null &&
        reply.flowEdit?.state == flowEditDone &&
        config.config.comfy.flows.any(
          (f) => f.id == reply.flowEdit!.flow && f.text == kept.after,
        );
  }

  void undoFlowEdit(ChatMessage reply) {
    if (!canUndoFlowEdit(reply)) return;
    comfy.putText(reply.flowEdit!.flow, _flowUndo.remove(reply.time)!.before);
    _setFlowEdit(reply, flowEditBack);
  }

  void _setFlowEdit(ChatMessage reply, String state) => _updateAt(reply.time)((
    m,
  ) {
    final note = m.flowEdit;
    return note == null
        ? m
        : m.copyWith(
            flowEdit: (flow: note.flow, changes: note.changes, state: state),
          );
  });
}
