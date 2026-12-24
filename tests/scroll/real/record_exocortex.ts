// The bytes Exocortex's TUI writes while a made-up conversation scrolls, from
// its own renderer: bun record_exocortex.ts EXOCORTEX/tui/src >exocortex.rec
// (the lines of a recording: see record_nvim.py)
const src = process.argv[2]!;
const { render } = await import(`${src}/render`);
const { createInitialState } = await import(`${src}/state`);
const { setScrollRegionsEnabled } = await import(`${src}/frame`);
const { SmoothScroller, markScrollIntent, setSmoothScroller } = await import(`${src}/smoothscroll`);

let now = 1000;
const lines: string[] = [];
const put = (s: string) => { if (s) lines.push(JSON.stringify({ t: now, s: Buffer.from(s, "utf8").toString("latin1") })); };
function frame(state: any) {
  let out = "";
  const write = process.stdout.write;
  process.stdout.write = ((chunk: any) => { out += typeof chunk === "string" ? chunk : Buffer.from(chunk).toString("utf8"); return true; }) as any;
  try { render(state); } finally { process.stdout.write = write; }
  put(out);
}
setScrollRegionsEnabled(true);
put("\x1b[?1049h\x1b[?25l\x1b[?2032h");
for (const tasks of [false, true]) {
  const state: any = createInitialState();
  Object.assign(state, { cols: 120, rows: 30, convId: "c0" });
  state.sidebar.open = true;
  state.sidebar.conversations = Array.from({ length: 20 }, (_, i) => ({
    id: `c${i}`, provider: state.provider, model: state.model, effort: state.effort, fastMode: state.fastMode, createdAt: 1, updatedAt: 1000 - i,
    messageCount: 1, title: `Conversation ${i}`, marked: false, pinned: i < 2, streaming: false, unread: false, sortOrder: i, tasks: [],
  }));
  if (tasks) state.sidebar.conversations[0].tasks = [{ id: "child", kind: "subagent", title: "Count the boats", startedAt: Date.now() - 2000 }];
  state.messages = Array.from({ length: 60 }, (_, i) => i % 3 === 0
    ? { role: "user", text: `How many boats are there on day ${i}?`, metadata: null }
    : { role: "assistant", blocks: [{ type: "text", text: `Day ${i}: ` + "**boats** and `ships` in the harbour, ".repeat(i % 5 + 1) + (i % 4 ? "" : "\n\n- red ones\n- blue ones ⛵ 日本") }], metadata: null });
  const smooth = new SmoothScroller(100, () => now, 30);
  smooth.useImageClip(true);
  setSmoothScroller(state, smooth);
  put("\x1b[2J");
  frame(state);
  const run = (ms: number) => { for (let i = 0; i < ms / 4; i++) { now += 4; if (smooth.needsLayout()) frame(state); } };
  const scroll = (by: number, ms: number) => { markScrollIntent(state); state.scrollOffset = Math.max(0, state.scrollOffset + by); frame(state); run(ms); };
  run(100);
  for (const [by, ms] of [[3, 200], [3, 30], [3, 30], [3, 30], [-3, 30], [-3, 200], [12, 60], [-5, 40], [90, 250], [-3, 10], [-3, 10], [-3, 10], [-3, 10], [-3, 300], [-500, 300]]) scroll(by!, ms!);
  // a new answer grows at the bottom while it is followed
  for (let i = 0; i < 12; i++) {
    const last = state.messages[state.messages.length - 1];
    last.blocks = [{ type: "text", text: last.blocks[0].text + `\n\nanother line ${i}` }];
    frame(state); run(i < 6 ? 60 : 160);
  }
  scroll(4, 50); scroll(-4, 300);
}
put("\x1b[?2032l\x1b[?1049l");
console.log(lines.join("\n"));
