import type { Register } from 'claude-code'

// 덜 온 JSON 에서 commands 문자열만 꺼낸다
const partial = (json: string): string | undefined => {
  const m = json.match(/"commands"\s*:\s*"((?:[^"\\]|\\.)*)/)
  if (!m) return undefined
  try {
    return JSON.parse(`"${(m[1] ?? '').replace(/\\u[0-9a-fA-F]{0,3}$/, '')}"`)
  } catch {
    return undefined
  }
}

const send = async ($: any, text: string, final: boolean) => {
  const token = await $.fs.read(`${await $.env.get('HOME')}/.voice-screen/token`)
  const res = await $.http.fetch('http://localhost:47821/ink', {
    method: 'POST',
    headers: { 'X-Ink-Token': String(token).trim() },
    body: JSON.stringify({ text, final }),
  })
  if (!res.ok) throw new Error(`Hammerspoon answered ${res.status}`)
}

export const register: Register = (on) => {
  on('session.start', async ($, e, next) => {
    await $.tool.register({
      name: 'draw',
      description:
        'Draw live on the user screen (click-through, fades after 30s; each call replaces the last). One command per line, coordinates in pixels of latest.jpg (1440 wide): "pen x,y x,y x,y ..." draws a freehand stroke through the points (make arrows, circles, underlines yourself); "say x,y text" puts a speech bubble with its top-left there (\\n for line breaks); "ask x,y text" is a speech bubble for something the user must decide: it stays, through later draw calls too, until the user clicks its close button or you send "done". "done" alone on a line removes every ask bubble: send it once the user has answered. Order lines the way you want them to appear.',
      inputSchema: { type: 'object', properties: { commands: { type: 'string' } }, required: ['commands'] },
      isDeferred: false,
    })
    return next(e)
  })

  on('tool.call', { tool: /voice-screen__draw$/ }, async ($, e) => {
    try {
      await send($, String((e as any).input?.commands ?? (e as any).commands ?? ''), true)
      return { result: 'drawn' }
    } catch (err) {
      return { result: `draw failed: ${String(err)}` }
    }
  })

  on('turn.step', async function* ($, e, next) {
    const calls = new Map<number, string>()
    const stream = next(e)
    let step
    while (!(step = await stream.next()).done) {
      const c = step.value
      if (c.kind === 'tool' && /voice-screen__draw$/.test(c.name)) calls.set(c.index, '')
      if (c.kind === 'input' && calls.has(c.index)) {
        const json = (calls.get(c.index) ?? '') + c.json
        calls.set(c.index, json)
        const text = partial(json)
        // 그리기가 실패해도 모델 응답 흐름은 막지 않는다
        if (text) await send($, text, false).catch(() => {})
      }
      yield c
    }
    return step.value
  })
}
