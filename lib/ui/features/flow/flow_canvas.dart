import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/harness/comfy_canvas.dart';
import '../../../core/harness/comfyui.dart';
import '../../../l10n/l10n.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../studio/comfy_panel.dart' show pickComfyName;
import 'flow_dialogs.dart';

part 'flow_canvas_paint.dart';

/// 模拟画布(2026-12-14 用户要求:不用打开 ComfyUI 也能改工作流):Penna 自己画节点和连线。
///
/// 拖空白处移动、滚轮缩放、拖节点、从接口拉线、点一项就改;点标题左边的箭头(或双击标题)
/// 展开、收起;双击空白处加节点,
/// 右键是菜单。改的是 [doc],每改完一步调 [onChanged]。
// ponytail: 只管常用的改法;分组不能拖、没有框选,节点里的图片预览、专用面板
// 不画。要这些时切到 ComfyUI 网页。
class FlowCanvas extends StatefulWidget {
  const FlowCanvas({
    super.key,
    required this.doc,
    required this.view,
    required this.onChanged,
    this.onSave,
  });

  final FlowDoc doc;

  /// 换了它就重新看全部(换了一个工作流);同一个工作流重读时留在原处。
  final Object view;
  final VoidCallback onChanged;

  /// Ctrl+S;现在不能存时是 null。
  final VoidCallback? onSave;

  @override
  State<FlowCanvas> createState() => _FlowCanvasState();
}

/// 点在哪:哪个节点的哪一项、哪个接口。
typedef _Hit = ({
  _NodeBox? box,
  FlowField? field,
  FlowPort? input,
  int? output,
});

const _nothing = (box: null, field: null, input: null, output: null);

/// 挪了多远才算拖,不算点。
const _dragSlop = 4.0;

class _FlowCanvasState extends State<FlowCanvas> {
  final _focus = FocusNode(debugLabel: 'flow');
  final _texts = <(String, double, double, int, int), TextPainter>{};

  Offset _offset = Offset.zero;
  double _scale = 1;
  Size _size = Size.zero;
  bool _fitted = false;

  final _selected = <String>{};
  Map<String, _NodeBox>? _known;
  int _version = 0;

  // 正按着的这一下。
  Offset? _down, _last;
  _Hit _hit = _nothing;
  int _buttons = 0;
  bool _dragging = false;

  /// 正在拉线:从哪个节点的第几个输出([forward]),或哪个输入。
  ({String node, int slot, String input, String type, bool forward})? _pulling;
  Offset _pullTo = Offset.zero;

  DateTime _lastTap = DateTime(0);
  Offset _lastTapAt = Offset.zero;

  FlowDoc get doc => widget.doc;

  Map<String, _NodeBox> get _boxes =>
      _known ??= {for (final n in doc.nodes) n.id: _NodeBox(n)};

  @override
  void didUpdateWidget(FlowCanvas old) {
    super.didUpdateWidget(old);
    if (old.doc != widget.doc) {
      _known = null;
      _selected.removeWhere((id) => doc.node(id) == null);
      _pulling = null;
    }
    if (old.view != widget.view) {
      _selected.clear();
      _fitted = false;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// 改完一步:重新摆、重画,交出去存。
  void _changed() {
    setState(() {
      _known = null;
      _version++;
      _selected.removeWhere((id) => doc.node(id) == null);
    });
    widget.onChanged();
  }

  Offset _toFlow(Offset local) => (local - _offset) / _scale;

  /// 工作流里的一点在窗口的哪里(测试里摆鼠标用)。
  @visibleForTesting
  Offset toScreen(Offset at) => (context.findRenderObject()! as RenderBox)
      .localToGlobal(at * _scale + _offset);

  void _fit() {
    if (_size.isEmpty) return;
    final boxes = _boxes.values;
    if (boxes.isEmpty) return;
    final all = boxes
        .map((b) => b.full)
        .reduce((a, b) => a.expandToInclude(b))
        .inflate(40);
    _scale = math
        .min(_size.width / all.width, _size.height / all.height)
        .clamp(0.08, 1.0);
    _offset = _size.center(Offset.zero) - all.center * _scale;
  }

  void _zoom(double by, [Offset? at]) => setState(() {
    final focus = at ?? _size.center(Offset.zero);
    final next = (_scale * by).clamp(0.08, 3.0);
    _offset = focus - (focus - _offset) * (next / _scale);
    _scale = next;
  });

  _Hit _find(Offset local) {
    final at = _toFlow(local);
    // 接口小,缩小时也要点得中:按屏幕上的距离算。
    final near = math.max(_portR + 4, 11 / _scale);
    for (final box in _boxes.values.toList().reversed) {
      if (!box.full.inflate(near).contains(at)) continue;
      for (var i = 0; i < box.node.outputs.length; i++) {
        if ((box.output(i) - at).distance <= near) {
          return (box: box, field: null, input: null, output: i);
        }
      }
      for (final p in box.inputs) {
        if ((box.input(p.name) - at).distance <= near) {
          return (box: box, field: null, input: p, output: null);
        }
      }
      if (!box.full.contains(at)) continue;
      for (final (f, rect) in box.fieldRects) {
        if (rect.contains(at)) {
          return (box: box, field: f, input: null, output: null);
        }
      }
      return (box: box, field: null, input: null, output: null);
    }
    return _nothing;
  }

  void _onDown(PointerDownEvent e) {
    _focus.requestFocus();
    _down = _last = e.localPosition;
    _buttons = e.buttons;
    _dragging = false;
    _hit = e.buttons == kMiddleMouseButton ? _nothing : _find(e.localPosition);
    final id = _hit.box?.node.id;
    if (id == null) return;
    final more =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isShiftPressed;
    setState(() {
      if (more) {
        if (!_selected.remove(id)) _selected.add(id);
      } else if (!_selected.contains(id)) {
        _selected
          ..clear()
          ..add(id);
      }
    });
  }

  void _onMove(PointerMoveEvent e) {
    final down = _down, last = _last;
    if (down == null || last == null) return;
    if (!_dragging) {
      if ((e.localPosition - down).distance < _dragSlop) return;
      _dragging = true;
      _startDrag();
    }
    final by = e.localPosition - last;
    _last = e.localPosition;
    setState(() {
      if (_pulling != null) {
        _pullTo = _toFlow(e.localPosition);
      } else if (_hit.box != null && _buttons == kPrimaryMouseButton) {
        doc.move(_selected, by.dx / _scale, by.dy / _scale);
        _known = null;
      } else {
        _offset += by;
      }
    });
  }

  void _startDrag() {
    final box = _hit.box;
    if (box == null || _buttons != kPrimaryMouseButton) return;
    final id = box.node.id;
    if (_hit.output case final slot?) {
      _pulling = (
        node: id,
        slot: slot,
        input: '',
        type: box.node.outputs[slot].type,
        forward: true,
      );
    } else if (_hit.input case final port?) {
      final wire = doc.wires
          .where((w) => w.to == id && w.input == port.name)
          .firstOrNull;
      // 接着线的:把线从这一头拿下来;空着的:倒着拉一条。
      if (wire != null) {
        doc.disconnect(id, port.name);
        _known = null;
        _pulling = (
          node: wire.from,
          slot: wire.slot,
          input: '',
          type: wire.type,
          forward: true,
        );
      } else {
        _pulling = (
          node: id,
          slot: 0,
          input: port.name,
          type: port.type,
          forward: false,
        );
      }
    } else {
      doc.mark();
    }
    _pullTo = _toFlow(_last!);
  }

  void _onUp(PointerUpEvent e) {
    final down = _down;
    final pulling = _pulling;
    final dragged = _dragging;
    final hit = _hit;
    final buttons = _buttons;
    _down = _last = null;
    _pulling = null;
    _dragging = false;
    if (down == null) return;
    if (pulling != null) {
      _drop(pulling, e.localPosition, e.position, moved: hit.input != null);
      return;
    }
    if (dragged) {
      if (hit.box != null && buttons == kPrimaryMouseButton) _changed();
      setState(() {});
      return;
    }
    if (buttons == kSecondaryMouseButton) {
      _menu(hit, e.localPosition, e.position);
      return;
    }
    if (buttons != kPrimaryMouseButton) return;
    final now = DateTime.now();
    final twice =
        now.difference(_lastTap) < kDoubleTapTimeout &&
        (e.localPosition - _lastTapAt).distance < 12;
    _lastTap = twice ? DateTime(0) : now;
    _lastTapAt = e.localPosition;
    if (hit.box == null) {
      setState(_selected.clear);
      if (twice) _addNode(_toFlow(e.localPosition));
    } else if (_foldsAt(hit.box!, _toFlow(e.localPosition), twice: twice)) {
      doc.collapse({hit.box!.node.id}, on: !hit.box!.node.collapsed);
      _changed();
    } else if (hit.field case final f?) {
      _edit(hit.box!, f, _toFlow(e.localPosition));
    }
  }

  /// 点在 [at] 是要展开 / 收起吗:点箭头,或双击标题。
  bool _foldsAt(_NodeBox box, Offset at, {required bool twice}) =>
      box.arrow.contains(at) || twice && box.title.contains(at);

  /// 按到一半被系统打断(弹出别的窗口):拖到哪算哪,马上存;正在拉的线扔掉。
  void _onCancel(PointerCancelEvent e) {
    final moved =
        _dragging && _hit.box != null && _buttons == kPrimaryMouseButton;
    _down = _last = null;
    _pulling = null;
    _dragging = false;
    moved ? _changed() : setState(() {});
  }

  /// 松开正在拉的线:落在接口上、或节点上(接第一个对得上的);落在空白处就加一个能接的节点
  /// ([moved]:本来接着的线拿下来扔在空白处,就是断开)。
  Future<void> _drop(
    ({String node, int slot, String input, String type, bool forward}) p,
    Offset local,
    Offset global, {
    required bool moved,
  }) async {
    final hit = _find(local);
    final box = hit.box;
    if (box != null && box.node.id != p.node) {
      if (p.forward) {
        final into =
            hit.input ??
            box.inputs
                .where((i) => i.link == null && sameComfyType(p.type, i.type))
                .firstOrNull ??
            box.inputs.where((i) => sameComfyType(p.type, i.type)).firstOrNull;
        if (into != null && sameComfyType(p.type, into.type)) {
          doc.connect(p.node, p.slot, box.node.id, into.name);
          return _changed();
        }
      } else {
        final outs = box.node.outputs;
        final slot =
            hit.output ?? outs.indexWhere((o) => sameComfyType(o.type, p.type));
        if (slot >= 0 && sameComfyType(outs[slot].type, p.type)) {
          doc.connect(box.node.id, slot, p.node, p.input);
          return _changed();
        }
      }
      showToast(context, tr('类型对不上,接不了'), warn: true);
    } else if (box == null && !(moved && p.forward)) {
      setState(() {});
      return _addNode(_toFlow(local), from: p);
    }
    if (moved && p.forward) return _changed();
    setState(() {});
  }

  /// 挑一种节点加在 [at];[from] 是正拉着的线,只列接得上的、加完接上。
  Future<void> _addNode(
    Offset at, {
    ({String node, int slot, String input, String type, bool forward})? from,
  }) async {
    if (doc.specs.isEmpty) {
      showToast(context, tr('还没有节点资料,先连上一次 ComfyUI'), warn: true);
      return;
    }
    bool fits(NodeSpec s) =>
        from == null ||
        (from.forward
            ? s.inputs.any(
                (i) => !i.isWidget && sameComfyType(from.type, i.type),
              )
            : s.outputs.any((o) => sameComfyType(o.type, from.type)));
    final spec = await pickNodeSpec(context, doc.specs, fits);
    if (spec == null || !mounted) return;
    final id = doc.add(spec.type, at.dx, at.dy + _titleH);
    if (from != null && from.forward) {
      final into = spec.inputs.firstWhere(
        (i) => !i.isWidget && sameComfyType(from.type, i.type),
      );
      doc.connect(from.node, from.slot, id, into.name);
    } else if (from != null) {
      final slot = spec.outputs.indexWhere(
        (o) => sameComfyType(o.type, from.type),
      );
      doc.connect(id, slot, from.node, from.input);
    }
    _selected
      ..clear()
      ..add(id);
    _changed();
  }

  Future<void> _edit(_NodeBox box, FlowField f, Offset at) async {
    final id = box.node.id;
    final spec = doc.inputOf(id, f.name);
    final value = f.value;
    Object? next;
    if (value is Map) {
      // LoRA 一项:点左边是开关,点别处改权重。
      if (at.dx < box.node.x + _pad + 34) {
        next = {...value, 'on': value['on'] == false};
      } else {
        final asked = await askFlowText(
          context,
          '${value['lora']}'.split(RegExp(r'[\\/]')).last,
          '${value['strength'] ?? 1}',
        );
        final n = num.tryParse(asked?.trim() ?? '');
        if (n != null) next = {...value, 'strength': n};
      }
    } else if (value is bool) {
      next = !value;
    } else if (spec?.options case final options? when options.isNotEmpty) {
      next = await pickComfyName(context, f.name, options);
    } else {
      final asked = await askFlowText(
        context,
        box.node.note ? box.node.title : f.name,
        '${value ?? ''}',
        multiline: spec?.multiline ?? box._isLong(f),
      );
      if (asked != null) {
        final number =
            value is num || const {'INT', 'FLOAT'}.contains(spec?.type);
        next = number ? num.tryParse(asked.trim()) : asked;
        if (number) {
          next = _inRange(next as num?, spec);
          if (next == null && mounted) {
            showToast(context, _rangeText(spec), warn: true);
          }
        }
      }
    }
    if (next == null || !mounted || next == value) return;
    if (doc.setField(id, f.name, next)) _changed();
  }

  num? _inRange(num? n, NodeInput? spec) =>
      n == null || n < (spec?.min ?? n) || n > (spec?.max ?? n)
      ? null
      : spec?.type == 'INT'
      ? n.round()
      : n;

  String _rangeText(NodeInput? spec) => spec?.min == null || spec?.max == null
      ? tr('要填数字')
      : tr('要填 {0} 到 {1} 的数字', [spec!.min, spec.max]);

  Future<void> _menu(_Hit hit, Offset local, Offset global) async {
    final box = hit.box;
    if (box == null) {
      final add = tr('添加节点'), all = tr('看全部');
      final picked = await popMenu(context, global, [add, all]);
      if (picked == add) await _addNode(_toFlow(local));
      if (picked == all) setState(_fit);
      return;
    }
    final ids = {..._selected, box.node.id};
    final on = box.node.off;
    final skip = on ? tr('启用') : tr('绕过');
    final small = box.node.collapsed;
    final fold = small ? tr('展开') : tr('收起');
    final copy = tr('复制'), remove = tr('删除');
    final picked = await popMenu(context, global, [skip, fold, copy, remove]);
    if (picked == skip) doc.bypass(ids, on: !on);
    if (picked == fold) doc.collapse(ids, on: !small);
    if (picked == copy) {
      final made = doc.duplicate(ids);
      _selected
        ..clear()
        ..addAll(made);
    }
    if (picked == remove) doc.remove(ids);
    if (picked != null) _changed();
  }

  void _undo() {
    if (!doc.canUndo) return;
    doc.undo();
    _changed();
  }

  void _redo() {
    if (!doc.canRedo) return;
    doc.redo();
    _changed();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;
    if (ctrl && key == LogicalKeyboardKey.keyZ) {
      shift ? _redo() : _undo();
    } else if (ctrl && key == LogicalKeyboardKey.keyS) {
      widget.onSave?.call();
    } else if (ctrl && key == LogicalKeyboardKey.keyY) {
      _redo();
    } else if (_selected.isNotEmpty &&
        (key == LogicalKeyboardKey.delete ||
            key == LogicalKeyboardKey.backspace)) {
      doc.remove({..._selected});
      _changed();
    } else if (ctrl && _selected.isNotEmpty && key == LogicalKeyboardKey.keyB) {
      final on = doc.node(_selected.first)?.off ?? false;
      doc.bypass({..._selected}, on: !on);
      _changed();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = _pulling;
    final from = p == null ? null : _boxes[p.node];
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        if (!_fitted) {
          _fitted = true;
          _fit();
        }
        return Stack(
          children: [
            Positioned.fill(
              child: Focus(
                focusNode: _focus,
                onKeyEvent: _onKey,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _onDown,
                  onPointerMove: _onMove,
                  onPointerUp: _onUp,
                  onPointerCancel: _onCancel,
                  onPointerSignal: (e) {
                    if (e is PointerScrollEvent) {
                      _zoom(
                        e.scrollDelta.dy > 0 ? 1 / 1.12 : 1.12,
                        e.localPosition,
                      );
                    }
                  },
                  child: CustomPaint(
                    painter: _FlowPainter(
                      doc: doc,
                      boxes: _boxes,
                      offset: _offset,
                      scale: _scale,
                      selected: _selected,
                      pull: from == null
                          ? null
                          : (
                              from: p!.forward
                                  ? from.output(p.slot)
                                  : from.input(p.input),
                              to: _pullTo,
                              forward: p.forward,
                              type: p.type,
                            ),
                      missing: doc.missing,
                      texts: _texts,
                      font: DefaultTextStyle.of(context).style,
                      version: _version,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(right: 14, bottom: 34, child: _tools()),
          ],
        );
      },
    );
  }

  Widget _tools() {
    Widget button(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      icon: Icon(icon),
      iconSize: 17,
      visualDensity: VisualDensity.compact,
      color: PennaColors.slate700,
      tooltip: tip,
      onPressed: onTap,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: PennaColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: PennaColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(
            Icons.add,
            tr('添加节点'),
            () => _addNode(_toFlow(_size.center(Offset.zero))),
          ),
          button(Icons.undo, tr('撤销'), doc.canUndo ? _undo : null),
          button(Icons.redo, tr('重做'), doc.canRedo ? _redo : null),
          button(Icons.remove, tr('缩小'), () => _zoom(1 / 1.25)),
          SizedBox(
            width: 40,
            child: Text(
              '${(_scale * 100).round()}%',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: PennaColors.slate500),
            ),
          ),
          button(Icons.zoom_in, tr('放大'), () => _zoom(1.25)),
          button(Icons.fit_screen, tr('看全部'), () => setState(_fit)),
        ],
      ),
    );
  }
}
