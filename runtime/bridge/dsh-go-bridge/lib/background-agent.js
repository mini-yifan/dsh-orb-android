// Phone Orb -> local background worker.
//
// The floating-ball preset has no file/long-task tools of its own. This module
// adds the same shape the desktop Computer Use preset has: a `background_agent`
// tool that opens one first-class Session running the phone's `phone-background`
// preset, queues the task there, and parks a completion notice on the Orb
// session when that Session goes idle. Status and stop keep the caller's own
// background sessions apart from sessions other Orbs started.
//
// The module lives in dsh-go-bridge because the bridge is already installed at a
// fixed absolute path in the phone rootfs. Its only imports are DSH runtime
// packages, resolved through /opt/dsh-go/node_modules -> ../dsh/node_modules.
import { defineTool } from '@deepseek-ai/dsh-tools'
import { createUserMessage } from '@deepseek-ai/dsh-llm'

export const name = 'tool-background-agent'
export const inject = ['tools', 'sessionController']

const PRESET = 'phone-background'
const NOTICE_MAX = 4000
export const STOP_WAIT_MS = 8000
const ROLE = 'You are the background worker for the phone Orb. You do not talk to the user. '
  + 'Do the task with the workspace, shell, web and the phone tools you have. '
  + 'When you create files the Orb may need, reply with their paths. Keep the final reply short and factual.'
const DESCRIPTION = 'Delegate one stretch of work to this phone\'s background mode. '
  + 'Use it for file work, long shell or web work, or anything that should keep running after the user leaves this chat. '
  + 'A new background session runs the phone-background preset and appears in the phone app under the same workspace. '
  + 'Omit session_id to start a new task; pass the session_id from an earlier result to continue or modify that task. '
  + 'When session_id is currently running, mode defaults to "interrupt": it immediately cancels the running step, drops stale queued follow-ups, and runs the updated task right away. Pass mode: "queue" only if the user explicitly asks to wait for the current task to finish first. '
  + 'The call returns once accepted. A notice arrives later when the background session is idle; then decide again and tell the user the short result. '
  + 'Do not use this for visible screen work in this chat; use the phone tools here.'
const STATUS_DESCRIPTION = 'List the background sessions this Orb chat started, with their task, working directory and running or idle status. '
  + 'Does not include sessions from other Orb chats or the main app.'
const STOP_DESCRIPTION = 'Stop one background session this Orb chat started, drop queued follow-ups, and wait briefly to confirm it actually becomes idle. '
  + 'Never tell the user a background task is stopped unless this tool returns stopped: true.'

/** caller session id -> (background session id -> record) */
const byCaller = new Map()
/** session id -> serialization promise tail */
const sessionLocks = new Map()

async function withSessionLock(sessionId, operation) {
  const previous = sessionLocks.get(sessionId) ?? Promise.resolve()
  let release
  const current = new Promise(resolve => {
    release = resolve
  })
  const tail = previous.then(() => current, () => current)
  sessionLocks.set(sessionId, tail)
  await previous.catch(() => undefined)
  try {
    return await operation()
  } finally {
    release()
    if (sessionLocks.get(sessionId) === tail) sessionLocks.delete(sessionId)
  }
}

function hasPendingInbox(agent) {
  return (agent?.inbox?.nextTurn?.length ?? 0) > 0 || (agent?.inbox?.nextStep?.length ?? 0) > 0
}

async function waitForAgentIdle(agent, timeoutMs, signal) {
  if (agent.status !== 'running') return true
  if (signal?.aborted) return false
  let timer
  let onAbort
  try {
    await Promise.race([
      agent.whenIdle().catch(() => undefined),
      new Promise(resolve => {
        timer = setTimeout(resolve, timeoutMs)
        timer.unref?.()
      }),
      ...(signal === undefined ? [] : [
        new Promise(resolve => {
          onAbort = () => resolve()
          signal.addEventListener('abort', onAbort, { once: true })
        }),
      ]),
    ])
  } finally {
    if (timer !== undefined) clearTimeout(timer)
    if (signal !== undefined && onAbort !== undefined) signal.removeEventListener('abort', onAbort)
  }
  return agent.status !== 'running'
}

function callerOf(exec) {
  if (exec.agent === undefined) throw new Error('background_agent requires a calling Orb session')
  return exec.agent
}

function callerMap(callerId) {
  let map = byCaller.get(callerId)
  if (map === undefined) {
    map = new Map()
    byCaller.set(callerId, map)
  }
  return map
}

function lastAssistantText(agent) {
  try {
    const messages = agent.session.deriveMessages()
    for (let index = messages.length - 1; index >= 0; index -= 1) {
      const message = messages[index]
      if (message?.role !== 'assistant') continue
      const text = message.content
        .filter(block => block.type === 'text')
        .map(block => block.text)
        .join('\n')
        .trim()
      if (text !== '') return text
    }
  } catch {
    // A disposed or odd session simply has no final text.
  }
  return undefined
}

/** Whether the queued prompt is still parked in the worker inbox. */
function holdsPrompt(agent, requestId) {
  const parked = [
    ...(agent.inbox?.nextTurn ?? []),
    ...(agent.inbox?.nextStep ?? []),
  ]
  return parked.some(message => (
    message?.source?.kind === 'user'
    && 'rpcId' in message.source
    && message.source.rpcId === requestId
  ))
}

async function waitForIntervalStart(agent, requestId, signal) {
  for (let attempt = 0; attempt < 100 && holdsPrompt(agent, requestId); attempt += 1) {
    if (signal?.aborted) return
    await new Promise(resolve => {
      let onAbort
      const timer = setTimeout(() => {
        if (onAbort !== undefined) signal?.removeEventListener('abort', onAbort)
        resolve()
      }, 100)
      if (signal !== undefined) {
        onAbort = () => {
          clearTimeout(timer)
          resolve()
        }
        signal.addEventListener('abort', onAbort, { once: true })
      }
    })
  }
}

async function raceAbort(signal, promise) {
  if (signal?.aborted) return 'aborted'
  if (signal === undefined) {
    await promise
    return 'done'
  }
  let onAbort
  try {
    return await Promise.race([
      promise.then(() => 'done'),
      new Promise(resolve => {
        onAbort = () => resolve('aborted')
        signal.addEventListener('abort', onAbort, { once: true })
      }),
    ])
  } finally {
    if (onAbort !== undefined) signal.removeEventListener('abort', onAbort)
  }
}

function noticeText(sessionId, task, outcome, stopped) {
  const prefix = stopped
    ? `Background agent session ${sessionId} was stopped:\n${task}\n\nLast output before it stopped:\n${outcome}`
    : `Background agent session ${sessionId} finished this task:\n${task}\n\n${outcome}`
  const capped = prefix.length <= NOTICE_MAX ? prefix : `${prefix.slice(0, NOTICE_MAX - 1)}…`
  return stopped
    ? `${capped}\n\nDo not restart this task unless the user asks.`
    : capped
}

async function watchCompletion(ctx, owner, worker, sessionId, task, requestId, record, signal) {
  try {
    await waitForIntervalStart(worker, requestId, signal)
    if (signal?.aborted) return
    if (await raceAbort(signal, worker.whenIdle()) === 'aborted') return
    const outcome = lastAssistantText(worker) ?? 'The background session ended without a final assistant message.'
    if (await raceAbort(signal, owner.whenIdle()) === 'aborted') return
    const agents = ctx.get('agents')
    if (agents?.get(owner.id) !== owner) return
    if (signal?.aborted) return
    const text = noticeText(sessionId, task, outcome, record.stopped === true)
    const source = { kind: 'background-agent', form: 'notice', summary: `Background agent ${sessionId} finished` }
    try {
      owner.followup(createUserMessage({ content: [{ type: 'text', text }], source }))
    } catch {
      // Older hosts may reject an unknown source kind; the notice still has to
      // reach the model, so fall back to a user-role message.
      owner.followup(createUserMessage({ content: [{ type: 'text', text }], source: { kind: 'user' } }))
    }
  } catch (error) {
    if (signal?.aborted) return
    try {
      ctx.logger?.warn?.(`background_agent: completion watch failed: ${String(error)}`)
    } catch {
      // Disposed contexts may have no logger.
    }
  }
}

function recordTask(callerId, sessionId, record) {
  callerMap(callerId).set(sessionId, record)
}

async function inspectSessionHeader(ctx, controller, sessionId, fallbackCwd) {
  if (typeof controller.inspect === 'function') {
    const inspected = await controller.inspect(sessionId)
    if (inspected?.meta !== undefined) return inspected.meta
  }
  const liveHeader = ctx.get('agents')?.get(sessionId)?.session?.header
  if (liveHeader !== undefined) return liveHeader
  if (typeof controller.resolveAgent === 'function') {
    const resolved = await controller.resolveAgent(sessionId)
    if (resolved !== null && typeof resolved === 'object' && 'error' in resolved && resolved.error !== undefined) {
      throw new Error(`background_agent cannot resolve session "${sessionId}"`)
    }
    const target = resolved !== null && typeof resolved === 'object' && 'agent' in resolved
      ? resolved.agent
      : resolved
    if (target?.session?.header !== undefined) return target.session.header
  }
  return { agentPreset: PRESET, cwd: fallbackCwd }
}

function parseCreate(result) {
  const sessionId = result?.sessionId
  if (typeof sessionId !== 'string' || sessionId === '') throw new Error('background_agent: session/create returned no id')
  return sessionId
}

export function apply(ctx) {
  ctx.tools.register(defineTool({
    name: 'background_agent',
    description: DESCRIPTION,
    parameters: {
      task: { type: 'string', required: true, description: 'Task for the background session. Be specific about files and the expected result.' },
      session_id: { type: 'string', description: 'Existing background session from an earlier background_agent result, to continue or modify it.' },
      mode: {
        type: 'string',
        enum: ['interrupt', 'queue'],
        description:
          'Only used with session_id when that session is currently running. '
          + '"interrupt" (default): immediately cancel the current step, drop pending queue, and run the updated task. '
          + '"queue": wait for the current task to finish first (only when the user explicitly asks to wait).',
      },
      cwd: { type: 'string', description: 'Working directory for a new background session; omit to use this Orb session\'s directory.' },
    },
    output: {
      schema: {
        type: 'object',
        additionalProperties: false,
        properties: {
          accepted: { type: 'boolean', required: true },
          created: { type: 'boolean', required: true },
          session_id: { type: 'string', required: true },
          interrupted: { type: 'boolean' },
          interrupt_pending: { type: 'boolean' },
        },
      },
      render: (_args, value) => [{
        type: 'text',
        text: value.created
          ? `Background agent ${value.session_id} started.`
          : value.interrupted === true
            ? `Interrupted the previous step and started the updated task on background agent ${value.session_id}.`
            : value.interrupt_pending === true
              ? `Requested stop of the previous step and queued the updated task on background agent ${value.session_id} (it will start as soon as the previous step finishes stopping).`
              : `Background agent ${value.session_id} continued.`,
      }],
    },
    isConcurrencySafe: () => true,
    presentCall: args => ({
      card: 'generic',
      title: 'Background agent',
      kind: 'execute',
      rawInput: {
        task: args.task,
        ...(args.session_id === undefined ? {} : { session_id: args.session_id }),
        ...(args.mode === undefined ? {} : { mode: args.mode }),
        ...(args.cwd === undefined ? {} : { cwd: args.cwd }),
      },
    }),
    async execute(args, exec) {
      const caller = callerOf(exec)
      const task = typeof args.task === 'string' ? args.task.trim() : ''
      if (task === '') throw new Error('background_agent task must include non-whitespace text')
      const requested = typeof args.session_id === 'string' ? args.session_id.trim() : ''
      const mode = args.mode ?? 'interrupt'
      if (mode !== 'interrupt' && mode !== 'queue') {
        throw new Error(`background_agent mode must be "interrupt" or "queue", not "${String(mode)}"`)
      }
      const controller = ctx.get('sessionController')
      if (controller === undefined) throw new Error('background_agent: session controller is unavailable')

      const finishDispatch = async (sessionId, created, cwd, interrupted, interruptPending, previousRecord) => {
        previousRecord?.watch?.abort()
        const requestId = `background-agent-${Date.now()}-${Math.random().toString(36).slice(2)}`
        await controller.prompt({
          requestId,
          sessionId,
          mode: 'queue',
          content: [{ type: 'text', text: `${task}\n\n${ROLE}` }],
        }, exec.signal)

        const agents = ctx.get('agents')
        const owner = agents?.get(caller.id) ?? caller
        const worker = agents?.get(sessionId)
        const watch = worker !== undefined ? new AbortController() : undefined
        const record = { task, cwd, watch, stopped: false }
        recordTask(caller.id, sessionId, record)
        if (worker !== undefined && watch !== undefined) {
          void watchCompletion(ctx, owner, worker, sessionId, task, requestId, record, watch.signal)
        }
        return {
          accepted: true,
          created,
          session_id: sessionId,
          ...(interrupted ? { interrupted: true } : {}),
          ...(interruptPending ? { interrupt_pending: true } : {}),
        }
      }

      if (requested === '') {
        const directory = typeof args.cwd === 'string' && args.cwd.trim() !== ''
          ? args.cwd.trim()
          : caller.session?.header?.cwd
        const result = await controller.create({
          agentPreset: PRESET,
          ...(directory === undefined || directory === '' ? {} : { cwd: directory }),
        })
        const sessionId = parseCreate(result)
        return finishDispatch(sessionId, true, directory ?? '', false, false, undefined)
      }

      const sessionId = requested
      if (sessionId === caller.id) throw new Error('background_agent cannot target the Orb session itself')
      return withSessionLock(sessionId, async () => {
        const known = byCaller.get(caller.id)?.get(sessionId)
        if (known === undefined) {
          throw new Error(`background_agent can continue only a session this Orb chat started, not "${sessionId}"`)
        }
        const header = await inspectSessionHeader(ctx, controller, sessionId, known.cwd)
        if (header.origin === 'subagent') throw new Error(`background_agent cannot continue subagent session "${sessionId}"`)
        if (header.agentPreset !== PRESET) {
          throw new Error(`background_agent can continue only a background session, not "${header.agentPreset ?? 'unknown'}"`)
        }
        const cwd = header.cwd ?? known.cwd
        let interrupted = false
        let interruptPending = false
        if (mode === 'interrupt') {
          const worker = ctx.get('agents')?.get(sessionId)
          if (worker !== undefined && (worker.status === 'running' || hasPendingInbox(worker))) {
            known.watch?.abort()
            known.stopped = false
            worker.cancel({ kind: 'user' })
            const settled = await waitForAgentIdle(worker, STOP_WAIT_MS, exec.signal)
            interrupted = settled
            interruptPending = !settled
          }
        }
        return finishDispatch(sessionId, false, cwd, interrupted, interruptPending, known)
      })
    },
  }))

  ctx.tools.register(defineTool({
    name: 'background_agent_status',
    description: STATUS_DESCRIPTION,
    parameters: {},
    output: {
      schema: {
        type: 'object',
        additionalProperties: false,
        properties: {
          count: { type: 'integer', required: true },
          tasks: {
            type: 'array',
            required: true,
            items: {
              type: 'object',
              additionalProperties: false,
              properties: {
                session_id: { type: 'string', required: true },
                task: { type: 'string', required: true },
                cwd: { type: 'string', required: true },
                status: { type: 'string', required: true },
              },
            },
          },
        },
      },
      render: (_args, value) => [{
        type: 'text',
        text: value.count === 0
          ? 'No background sessions from this Orb chat.'
          : value.tasks.map(entry => `${entry.session_id}: ${entry.status} — ${entry.task} (${entry.cwd})`).join('\n'),
      }],
    },
    isConcurrencySafe: () => true,
    presentCall: () => ({ card: 'generic', title: 'Background agent status', kind: 'read' }),
    async execute(_args, exec) {
      const caller = callerOf(exec)
      const agents = ctx.get('agents')
      const tasks = [...(byCaller.get(caller.id) ?? [])].map(([sessionId, entry]) => ({
        session_id: sessionId,
        task: entry.task,
        cwd: entry.cwd,
        status: agents?.get(sessionId)?.status === 'running' ? 'running' : 'idle',
      }))
      return { count: tasks.length, tasks }
    },
  }))

  ctx.tools.register(defineTool({
    name: 'background_agent_stop',
    description: STOP_DESCRIPTION,
    parameters: {
      session_id: { type: 'string', required: true, description: 'Background session this Orb chat started.' },
    },
    output: {
      schema: {
        type: 'object',
        additionalProperties: false,
        properties: {
          accepted: { type: 'boolean', required: true },
          stopped: { type: 'boolean', required: true },
          status: { type: 'string', required: true },
          session_id: { type: 'string', required: true },
        },
      },
      render: (_args, value) => [{
        type: 'text',
        text: !value.accepted
          ? `Could not verify stop for background agent session ${value.session_id} (agent registry unavailable). Do not tell the user it is stopped.`
          : !value.stopped
            ? `Requested stop for background agent session ${value.session_id}, but it is still stopping (status: ${value.status}). Do not tell the user it is fully stopped yet; check background_agent_status shortly.`
            : `Stopped background agent session ${value.session_id}. The session is now idle.`,
      }],
    },
    isConcurrencySafe: () => false,
    presentCall: args => ({
      card: 'generic',
      title: 'Stop background agent',
      kind: 'execute',
      rawInput: { session_id: args.session_id },
    }),
    async execute(args, exec) {
      const caller = callerOf(exec)
      const sessionId = typeof args.session_id === 'string' ? args.session_id.trim() : ''
      if (sessionId === '') throw new Error('background_agent_stop session_id must be a non-empty id')
      return withSessionLock(sessionId, async () => {
        const known = byCaller.get(caller.id)?.get(sessionId)
        if (known === undefined) {
          throw new Error(`background_agent_stop can stop only a session this Orb chat started, not "${sessionId}"`)
        }
        known.watch?.abort()
        const agents = ctx.get('agents')
        if (agents === undefined) {
          return { accepted: false, stopped: false, status: 'unknown', session_id: sessionId }
        }
        const live = agents.get(sessionId)
        if (live === undefined) {
          known.stopped = true
          return { accepted: true, stopped: true, status: 'idle', session_id: sessionId }
        }
        live.cancel({ kind: 'user' })
        const settled = await waitForAgentIdle(live, STOP_WAIT_MS, exec.signal)
        if (settled) {
          known.stopped = true
          return { accepted: true, stopped: true, status: 'idle', session_id: sessionId }
        }
        return { accepted: true, stopped: false, status: 'running', session_id: sessionId }
      })
    },
  }))
}