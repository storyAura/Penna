// 「编辑工作流」页塞进 ComfyUI 网页的脚本(2026-12-14):把 Penna 的工作流放上画布,
// 改了就把整份画布传回去。只用 ComfyUI 前端的 app、app.api 和工作流列表(extensionManager.workflow)。
(() => {
  if (window.top !== window || window.__penna) return;
  const post = (m) => window.chrome?.webview?.postMessage(m);
  const tabs = () => window.app?.extensionManager?.workflow;
  const active = () => tabs()?.activeWorkflow?.path ?? null;
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  // [key] 是 Penna 里哪个工作流,[path] 是它在哪个标签页,[last] 是上次传回(或放上去)的样子。
  const P = { key: null, path: null, last: '', prompt: '', busy: false };
  window.__penna = P;

  P.ready = () =>
    !!(window.app?.graph && window.app?.canvas && window.app?.api && tabs()?.activeWorkflow);

  const graph = () => (app.rootGraph ?? app.graph).serialize();
  const read = () => JSON.stringify(graph());

  // 放一个工作流上去,放完(或放不上)报一声 opened。已经有它的标签页就用那一页,不越开越多。
  P.open = async (key, path, canvas) => {
    P.busy = true;
    try {
      const full = `workflows/${path}.json`;
      const tab = tabs().getWorkflowByPath?.(full);
      // 没有排版的(API 格式)由 ComfyUI 自己排一遍。
      if (canvas.nodes) await app.loadGraphData(canvas, true, true, tab ?? path);
      else await app.loadApiJson(canvas, path);
      await sleep(300);
      P.key = key;
      P.path = active();
      P.last = read();
    } finally {
      P.busy = false;
      post({ type: 'opened', key });
    }
  };

  // 改过就传回去;[now] 时不等。
  let timer = 0;
  const send = () => {
    if (P.busy || !P.key || active() !== P.path) return;
    const key = P.key;
    const text = read();
    if (text === P.last || P.busy || key !== P.key || active() !== P.path) return;
    P.last = text;
    post({ type: 'change', key, text });
  };
  P.flush = send;
  const later = () => {
    clearTimeout(timer);
    timer = setTimeout(send, 400);
  };

  // 眼前这个标签页的全文(用户在 ComfyUI 里开了别的工作流,要用它时)。
  P.current = () => {
    const w = tabs()?.activeWorkflow;
    return JSON.stringify({
      path: w?.path ?? '',
      saved: !!w?.isPersisted,
      text: read(),
    });
  };

  const start = () => {
    app.api.addEventListener('graphChanged', later);
    // 在画布上点「运行」:写着 {{prompt}} 的地方换成 Penna 眼前的提示词。
    const queue = app.api.queuePrompt.bind(app.api);
    app.api.queuePrompt = (number, data, ...rest) => {
      // ComfyUI 把花括号当随机选词,交出来的已经没有记号了:照画布上写的换。
      // ponytail: 只管最外层的节点,子图里面的不换。
      for (const node of graph().nodes) {
        const inputs = data?.output?.[node.id]?.inputs;
        if (!inputs) continue;
        for (const [k, v] of Object.entries(node.widgets_values_named ?? {})) {
          if (typeof v === 'string' && v.includes('{{prompt}}') && typeof inputs[k] === 'string') {
            inputs[k] = v.replaceAll('{{prompt}}', P.prompt);
          }
        }
      }
      return queue(number, data, ...rest);
    };
    let seen;
    setInterval(() => {
      if (P.busy || !P.path) return;
      const now = active();
      if (now === seen) return;
      seen = now;
      post({ type: 'tab', ours: now === P.path, path: now ?? '' });
    }, 500);
    post({ type: 'ready' });
  };
  const wait = setInterval(() => {
    if (!P.ready()) return;
    clearInterval(wait);
    setTimeout(start, 500);
  }, 250);
})();
