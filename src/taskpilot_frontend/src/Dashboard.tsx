import { useCallback, useEffect, useRef, useState } from 'react'
import type { FormEvent } from 'react'
import {
  ArrowDownRight, ArrowRight, Check, CheckCircle2, Circle, ClipboardList, Compass,
  LayoutGrid, ListTodo, LogOut, Pencil, Plus, RefreshCw, Sparkles, Trash2, X,
} from 'lucide-react'
import { ApiError, completeTask, createTask, deleteTask, getTasks, updateTask } from './api'
import type { Session, Task } from './api'

type Props = {
  session: Session
  onSignOut: (message?: string) => void
  onLogout: () => void
  loggingOut: boolean
}

type Filter = 'all' | 'open' | 'done'
type PriorityFilter = 'all' | 'Low' | 'Medium' | 'High'
type DueDateFilter = 'all' | 'with-date' | 'without-date' | 'overdue'
type TaskSort = 'recent' | 'due-date' | 'priority-desc' | 'priority-asc'

const priorityLabels: Record<string, string> = { Low: 'Baixa', Medium: 'Média', High: 'Alta' }
const priorityValues: Record<string, number> = { Low: 1, Medium: 2, High: 3 }

function localDate(date: Date): string {
  return `${date.getFullYear().toString().padStart(4, '0')}-${(date.getMonth() + 1).toString().padStart(2, '0')}-${date.getDate().toString().padStart(2, '0')}`
}

export function Dashboard({ session, onSignOut, onLogout, loggingOut }: Props) {
  const [tasks, setTasks] = useState<Task[]>([])
  const [loading, setLoading] = useState(true)
  const [hasLoaded, setHasLoaded] = useState(false)
  const [working, setWorking] = useState(false)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')
  const [filter, setFilter] = useState<Filter>('all')
  const [priorityFilter, setPriorityFilter] = useState<PriorityFilter>('all')
  const [dueDateFilter, setDueDateFilter] = useState<DueDateFilter>('all')
  const [taskSort, setTaskSort] = useState<TaskSort>('recent')
  const [showForm, setShowForm] = useState(false)
  const [editingTask, setEditingTask] = useState<Task | null>(null)
  const [deletingId, setDeletingId] = useState<number | null>(null)
  const [title, setTitle] = useState('')
  const [description, setDescription] = useState('')
  const [priority, setPriority] = useState(1)
  const [dueDate, setDueDate] = useState('')
  const [reload, setReload] = useState(0)
  const [now, setNow] = useState(() => new Date())
  const mutation = useRef<AbortController | null>(null)
  const active = useRef(true)

  useEffect(() => {
    const timer = window.setInterval(() => setNow(new Date()), 60_000)
    return () => window.clearInterval(timer)
  }, [])

  const handleError = useCallback((reason: unknown, fallback: string) => {
    if (reason instanceof ApiError && reason.status === 401) {
      onSignOut('Sua sessão expirou ou não é mais válida. Entre novamente.')
    } else if (reason instanceof ApiError && reason.status === 403) {
      setError('Você não tem permissão para realizar esta ação.')
    } else if (reason instanceof ApiError && reason.status === 400) {
      setError('Não foi possível salvar. Confira os dados e tente novamente.')
    } else {
      setError(fallback)
    }
  }, [onSignOut])

  useEffect(() => {
    active.current = true
    return () => {
      active.current = false
      mutation.current?.abort()
    }
  }, [])

  useEffect(() => {
    const controller = new AbortController()
    async function load() {
      setLoading(true)
      setError('')
      try {
        const result = await getTasks(session, controller.signal)
        if (!controller.signal.aborted) {
          setTasks(result)
          setHasLoaded(true)
        }
      } catch (reason) {
        if (!controller.signal.aborted) handleError(reason, 'Não foi possível carregar suas tarefas. Tente novamente.')
      } finally {
        if (!controller.signal.aborted) setLoading(false)
      }
    }
    void load()
    return () => controller.abort()
  }, [session, handleError, reload])

  async function submitTask(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const cleanTitle = title.trim()
    if (!cleanTitle) {
      setError('Informe um título para a tarefa.')
      return
    }
    const controller = new AbortController()
    mutation.current = controller
    setWorking(true)
    setError('')
    setMessage('')
    try {
      const deadline = dueDate ? `${dueDate}T23:59:59.9999999` : null
      if (editingTask) {
        const unchanged = dueDate === (editingTask.dueDate?.slice(0, 10) ?? '')
        await updateTask(session, editingTask.id, cleanTitle, description.trim(), priority, unchanged ? undefined : deadline, controller.signal)
      } else {
        await createTask(session, cleanTitle, description.trim(), priority, deadline, controller.signal)
      }
      if (!active.current || controller.signal.aborted) return
      setTitle('')
      setDescription('')
      setPriority(1)
      setDueDate('')
      setShowForm(false)
      setMessage(editingTask ? 'Tarefa atualizada.' : 'Tarefa criada. Um passo de cada vez!')
      setEditingTask(null)
      setFilter('all')
      setPriorityFilter('all')
      setDueDateFilter('all')
      setTaskSort('recent')
      setReload((value) => value + 1)
    } catch (reason) {
      if (active.current && !controller.signal.aborted) handleError(reason, editingTask ? 'Não foi possível atualizar a tarefa. Tente novamente.' : 'Não foi possível criar a tarefa. Tente novamente.')
    } finally {
      if (active.current && !controller.signal.aborted) setWorking(false)
      if (mutation.current === controller) mutation.current = null
    }
  }

  function startEditing(task: Task) {
    const value = priorityValues[task.priority]
    if (!value) {
      setError('Não foi possível editar esta tarefa: prioridade desconhecida.')
      return
    }
    setTitle(task.title)
    setDescription(task.description ?? '')
    setPriority(value)
    setDueDate(task.dueDate?.slice(0, 10) ?? '')
    setEditingTask(task)
    setDeletingId(null)
    setError('')
    setMessage('')
    setShowForm(true)
  }

  function closeForm() {
    setShowForm(false)
    setEditingTask(null)
    setTitle('')
    setDescription('')
    setPriority(1)
    setDueDate('')
  }

  async function removeTask(task: Task) {
    const controller = new AbortController()
    mutation.current = controller
    setWorking(true)
    setError('')
    setMessage('')
    try {
      await deleteTask(session, task.id, controller.signal)
      if (!active.current || controller.signal.aborted) return
      setTasks((current) => current.filter((item) => item.id !== task.id))
      setDeletingId(null)
      setMessage('Tarefa excluída permanentemente.')
    } catch (reason) {
      if (active.current && !controller.signal.aborted) handleError(reason, 'Não foi possível excluir a tarefa. Tente novamente.')
    } finally {
      if (active.current && !controller.signal.aborted) setWorking(false)
      if (mutation.current === controller) mutation.current = null
    }
  }

  async function markComplete(task: Task) {
    const controller = new AbortController()
    mutation.current = controller
    setWorking(true)
    setError('')
    setMessage('')
    try {
      await completeTask(session, task.id, controller.signal)
      if (!active.current || controller.signal.aborted) return
      setTasks((current) => current.map((item) => item.id === task.id ? { ...item, status: 'Concluída' } : item))
      setMessage('Tarefa concluída. Boa conquista!')
    } catch (reason) {
      if (active.current && !controller.signal.aborted) handleError(reason, 'Não foi possível concluir a tarefa. Tente novamente.')
    } finally {
      if (active.current && !controller.signal.aborted) setWorking(false)
      if (mutation.current === controller) mutation.current = null
    }
  }

  const completed = tasks.filter((task) => task.status === 'Concluída').length
  const open = tasks.length - completed
  const todayDate = localDate(now)
  const filteredTasks = [...tasks].reverse().filter((task) => {
    const matchesStatus = filter === 'all' || (filter === 'done' ? task.status === 'Concluída' : task.status !== 'Concluída')
    const matchesPriority = priorityFilter === 'all' || task.priority === priorityFilter
    const dueDate = task.dueDate?.slice(0, 10)
    const matchesDueDate = dueDateFilter === 'all' ||
      (dueDateFilter === 'with-date' && dueDate !== undefined) ||
      (dueDateFilter === 'without-date' && dueDate === undefined) ||
      (dueDateFilter === 'overdue' && dueDate !== undefined && task.status !== 'Concluída' && dueDate < todayDate)
    return matchesStatus && matchesPriority && matchesDueDate
  })
  const visible = taskSort === 'recent'
    ? filteredTasks
    : [...filteredTasks].sort((a, b) => {
      if (taskSort === 'due-date') {
        const aDate = a.dueDate?.slice(0, 10)
        const bDate = b.dueDate?.slice(0, 10)
        if (aDate === undefined) return bDate === undefined ? 0 : 1
        if (bDate === undefined) return -1
        return aDate.localeCompare(bDate)
      }
      const priorityDifference = (priorityValues[b.priority] ?? 0) - (priorityValues[a.priority] ?? 0)
      return taskSort === 'priority-desc' ? priorityDifference : -priorityDifference
    })
  const progress = tasks.length ? Math.round((completed / tasks.length) * 100) : 0
  const today = new Intl.DateTimeFormat('pt-BR', { day: 'numeric', month: 'long', year: 'numeric' }).format(now)

  return (
    <div className="app-shell">
      <aside className="sidebar">
        <div className="brand"><span className="brand-icon"><Compass size={22} strokeWidth={2.2} /></span><span>taskpilot<span className="brand-dot">.</span></span></div>
        <div className="sidebar-label">ESPAÇO DE TRABALHO</div>
        <div className="sidebar-active"><LayoutGrid size={18} /><span>Visão geral</span><span className="sidebar-indicator" /></div>
        <div className="sidebar-spacer" />
        <div className="sidebar-note"><Sparkles size={17} /><p>Grandes coisas começam com pequenos passos.</p></div>
        <div className="sidebar-account"><div className="avatar">U</div><div><strong>Minha conta</strong><small>Usuário #{session.userId}</small></div><button type="button" className="icon-button" onClick={onLogout} disabled={loggingOut} aria-label="Sair da conta" title="Sair"><LogOut size={18} /></button></div>
      </aside>
      <div className="main-column">
        <header className="topbar">
          <div className="mobile-brand brand"><span className="brand-icon"><Compass size={19} /></span><span>taskpilot<span className="brand-dot">.</span></span></div>
          <div className="breadcrumb"><span>Meu espaço</span><span className="breadcrumb-separator">/</span><strong>Visão geral</strong></div>
          <div className="topbar-right"><span className="topbar-date">{today}</span><button className="mobile-logout icon-button" type="button" onClick={onLogout} disabled={loggingOut} aria-label="Sair da conta"><LogOut size={19} /></button></div>
        </header>
        <main className="dashboard">
          <div className="dashboard-intro">
            <div><div className="eyebrow"><span className="status-dot" /> SEU ESPAÇO DE FOCO</div><h1>Olá, vamos organizar?</h1><p>Um lugar para seus planos ganharem movimento.</p></div>
            <button type="button" className="button button-primary new-task-button" onClick={() => { setShowForm(true); setError(''); setMessage('') }} disabled={showForm}><Plus size={19} /> Nova tarefa</button>
          </div>

          <section className="overview" aria-label="Resumo das tarefas">
            <div className="overview-heading"><div><span className="section-kicker">UM OLHAR RÁPIDO</span><h2>Seu progresso</h2></div><span className="overview-caption">Cada passo conta <ArrowDownRight size={17} /></span></div>
            <div className="stats">
              <div className="stat-card"><div className="stat-top"><span>NO TOTAL</span><span className="stat-icon stat-neutral"><ClipboardList size={18} /></span></div><strong>{hasLoaded ? tasks.length : '—'}</strong><small>tarefas criadas</small></div>
              <div className="stat-card"><div className="stat-top"><span>EM ABERTO</span><span className="stat-icon stat-orange"><ListTodo size={18} /></span></div><strong>{hasLoaded ? open : '—'}</strong><small>para fazer</small></div>
              <div className="stat-card stat-progress"><div className="stat-top"><span>CONCLUÍDAS</span><span className="stat-icon stat-green"><CheckCircle2 size={18} /></span></div><div className="stat-progress-value"><strong>{hasLoaded ? completed : '—'}</strong><span>{hasLoaded ? `${progress}%` : '—'}</span></div><div className="progress-track" role="progressbar" aria-label="Progresso das tarefas" aria-valuenow={progress} aria-valuemin={0} aria-valuemax={100}><span style={{ width: `${progress}%` }} /></div></div>
            </div>
          </section>

          {showForm && (
            <section className="task-form-card" aria-labelledby="new-task-title">
              <div className="form-heading"><div><span className="section-kicker">TIRE A IDEIA DA CABEÇA</span><h2 id="new-task-title">{editingTask ? 'Editar tarefa' : 'Nova tarefa'}</h2></div><button type="button" className="icon-button" onClick={closeForm} aria-label="Fechar formulário" disabled={working}><X size={20} /></button></div>
              <form onSubmit={submitTask}>
                <label>Título<input autoFocus maxLength={256} placeholder="O que você quer fazer?" value={title} onChange={(e) => setTitle(e.target.value)} required /></label>
                <label>Descrição <span className="optional">opcional</span><textarea rows={2} placeholder="Adicione algum detalhe..." value={description} onChange={(e) => setDescription(e.target.value)} /></label>
                <label>Prazo <span className="optional">opcional</span><input type="date" min="0001-01-01" max="9999-12-31" value={dueDate} onChange={(e) => setDueDate(e.target.value)} /></label>
                <div className="form-actions"><label>Prioridade<select value={priority} onChange={(e) => setPriority(Number(e.target.value))}><option value={1}>Baixa</option><option value={2}>Média</option><option value={3}>Alta</option></select></label><button className="button button-primary" type="submit" disabled={working}>{working ? 'Salvando...' : editingTask ? 'Salvar alterações' : 'Criar tarefa'} <ArrowRight size={17} /></button></div>
              </form>
            </section>
          )}

          <section className="tasks-section" aria-labelledby="tasks-title">
            <div className="tasks-heading"><div><span className="section-kicker">UM PASSO DE CADA VEZ</span><h2 id="tasks-title">Suas tarefas <span className="task-count">{hasLoaded ? tasks.length : '—'}</span></h2><p>Tudo o que precisa da sua atenção, em um só lugar.</p></div></div>
            {message && <div className="notice notice-success" role="status">{message}</div>}
            {error && <div className="notice notice-error" role="alert">{error}{!loading && <button type="button" onClick={() => setReload((value) => value + 1)}><RefreshCw size={14} /> Atualizar</button>}</div>}
            <div className="task-panel">
              <div className="filter-bar">
                <div className="status-filters" role="group" aria-label="Filtrar por status">
                  {([['all', 'Todas'], ['open', 'Em aberto'], ['done', 'Concluídas']] as const).map(([value, label]) => <button key={value} type="button" className={filter === value ? 'filter active' : 'filter'} aria-pressed={filter === value} onClick={() => setFilter(value)}>{label}</button>)}
                </div>
                <div className="task-filter-options">
                  <label className="task-filter-field">Filtrar prioridade<select aria-label="Filtrar por prioridade" value={priorityFilter} onChange={(event) => setPriorityFilter(event.target.value as PriorityFilter)}><option value="all">Todas</option><option value="Low">Baixa</option><option value="Medium">Média</option><option value="High">Alta</option></select></label>
                  <label className="task-filter-field">Filtrar prazo<select aria-label="Filtrar por prazo" value={dueDateFilter} onChange={(event) => setDueDateFilter(event.target.value as DueDateFilter)}><option value="all">Todos</option><option value="with-date">Com prazo</option><option value="without-date">Sem prazo</option><option value="overdue">Atrasadas</option></select></label>
                  <label className="task-filter-field">Ordenar<select aria-label="Ordenar tarefas" value={taskSort} onChange={(event) => setTaskSort(event.target.value as TaskSort)}><option value="recent">Mais recentes</option><option value="due-date">Prazo mais próximo</option><option value="priority-desc">Maior prioridade</option><option value="priority-asc">Menor prioridade</option></select></label>
                </div>
              </div>
              {loading ? <div className="empty-state"><p>Carregando suas tarefas...</p></div> : !hasLoaded ? <div className="empty-state"><p>Atualize a lista para tentar novamente.</p></div> : visible.length === 0 ? (
                <div className="empty-state"><div className="empty-icon"><ListTodo size={25} /></div><h3>{tasks.length === 0 ? 'Uma página em branco.' : 'Nada por aqui ainda.'}</h3><p>{tasks.length === 0 ? 'Comece criando sua primeira tarefa. O resto vem depois.' : 'Nenhuma tarefa neste filtro por enquanto.'}</p>{tasks.length === 0 && !showForm && <button type="button" className="text-button empty-action" onClick={() => setShowForm(true)}>Criar primeira tarefa <ArrowRight size={16} /></button>}</div>
              ) : (
                <ul className="task-list">
                  {visible.map((task) => (
                    <li className="task-item" key={task.id}>
                      {task.status === 'Concluída' ? <span className="task-done-icon" aria-label="Concluída"><Check size={16} /></span> : <button type="button" className="complete-button" aria-label={`Concluir ${task.title}`} title={task.status === 'Bloqueada' ? 'Esta tarefa está bloqueada' : 'Concluir tarefa'} disabled={working || task.status === 'Bloqueada'} onClick={() => void markComplete(task)}><Circle size={22} /></button>}
                      <div className="task-content"><h3 className={task.status === 'Concluída' ? 'task-title-done' : ''}>{task.title}</h3>{task.description && <p>{task.description}</p>}<div className="task-meta"><span className={task.status === 'Concluída' ? 'pill pill-done' : 'pill pill-open'}><span />{task.status}</span><span className="priority-label">Prioridade {priorityLabels[task.priority] || task.priority}</span>{task.dueDate && <span className={task.status !== 'Concluída' && task.dueDate.slice(0, 10) < todayDate ? 'due-date overdue' : 'due-date'}>Prazo: {task.dueDate.slice(0, 10).split('-').reverse().join('/')}{task.status !== 'Concluída' && task.dueDate.slice(0, 10) < todayDate && ' · Atrasada'}</span>}</div>
                        {deletingId === task.id && <div className="delete-confirmation"><p>Excluir esta tarefa permanentemente?</p><button type="button" className="text-button" disabled={working || showForm} onClick={() => setDeletingId(null)}>Cancelar</button><button type="button" className="text-button delete-action" disabled={working || showForm} onClick={() => void removeTask(task)}>Confirmar exclusão</button></div>}
                      </div>
                      <div className="task-actions">
                        <span className="task-id">#{task.id}</span>
                        <button type="button" className="icon-button" aria-label={`Editar ${task.title}`} disabled={working || showForm} onClick={() => startEditing(task)}><Pencil size={16} /></button>
                        <button type="button" className="icon-button" aria-label={`Excluir ${task.title}`} disabled={working || showForm} onClick={() => { setDeletingId(task.id); setError(''); setMessage('') }}><Trash2 size={16} /></button>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </section>
          <footer className="dashboard-footer"><span>Feito para o seu ritmo.</span><span>TASKPILOT <span className="footer-star">✳</span></span></footer>
        </main>
      </div>
    </div>
  )
}
