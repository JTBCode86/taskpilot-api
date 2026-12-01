import { useCallback, useEffect, useRef, useState } from 'react'
import { AuthScreen } from './AuthScreen'
import { Dashboard } from './Dashboard'
import { VerifyEmailScreen } from './VerifyEmailScreen'
import { ApiError, logout, refreshSession } from './api'
import type { Session } from './api'
import './App.css'

export default function App() {
  const [session, setSession] = useState<Session | null>(null)
  const [notice, setNotice] = useState('')
  const [actionNotice, setActionNotice] = useState('')
  const [error, setError] = useState('')
  const [errorAction, setErrorAction] = useState<'restore' | 'logout'>('restore')
  const [restoring, setRestoring] = useState(window.location.pathname !== '/verify-email')
  const [loggingOut, setLoggingOut] = useState(false)
  const generation = useRef(0)
  const signingOut = useRef(false)
  const refreshInFlight = useRef<Promise<Session> | null>(null)

  const refresh = useCallback(() => {
    if (!refreshInFlight.current) {
      const request = refreshSession()
      refreshInFlight.current = request
      const clear = () => {
        if (refreshInFlight.current === request) refreshInFlight.current = null
      }
      void request.then(clear, clear)
    }
    return refreshInFlight.current
  }, [])

  const restore = useCallback(async (previous?: Session) => {
    const currentGeneration = generation.current
    try {
      const next = await refresh()
      if (currentGeneration !== generation.current) return
      if (previous && next.userId !== previous.userId) {
        setSession(null)
        setError('')
        setNotice('A conta foi alterada em outra aba. Recarregue a página para continuar.')
      } else {
        setSession(next)
        setError('')
      }
    } catch (reason) {
      if (currentGeneration !== generation.current) return
      if (reason instanceof ApiError && reason.status === 401) {
        setSession(null)
        if (previous) setNotice('Sua sessão expirou ou não é mais válida. Entre novamente.')
        setError('')
      } else {
        setErrorAction('restore')
        setError('Não foi possível verificar sua sessão. Confira a conexão e tente novamente.')
      }
    } finally {
      if (currentGeneration === generation.current) setRestoring(false)
    }
  }, [refresh])

  useEffect(() => {
    if (window.location.pathname === '/verify-email') return
    const timer = window.setTimeout(() => void restore(), 0)
    return () => window.clearTimeout(timer)
  }, [restore])

  useEffect(() => {
    if (!session) return
    const remaining = Date.parse(session.expiresAt) - Date.now()
    const timer = window.setTimeout(() => void restore(session), Math.max(0, remaining))
    return () => window.clearTimeout(timer)
  }, [session, restore])

  const handleInvalidSession = useCallback(() => {
    if (session && !signingOut.current) {
      setActionNotice('A operação não foi concluída. Após renovar a sessão, tente novamente.')
      void restore(session)
    }
  }, [session, restore])

  async function signOut() {
    if (signingOut.current || !session) return
    signingOut.current = true
    generation.current++
    setLoggingOut(true)
    setError('')
    try {
      try {
        await logout(session)
      } catch (reason) {
        if (!(reason instanceof ApiError) || reason.status !== 401) throw reason
        let next: Session
        try {
          next = await refreshSession()
        } catch (refreshError) {
          if (!(refreshError instanceof ApiError) || refreshError.status !== 401) throw refreshError
          setSession(null)
          setNotice('Sua sessão expirou ou não é mais válida. Entre novamente.')
          return
        }
        if (next.userId !== session.userId) {
          setSession(null)
          setNotice('A conta foi alterada em outra aba. Recarregue a página para continuar.')
          return
        }
        await logout(next)
      }
      setSession(null)
      setActionNotice('')
      setNotice('Você saiu da sua conta.')
    } catch {
      setErrorAction('logout')
      setError('Não foi possível encerrar a sessão no servidor. Verifique a conexão e tente novamente.')
    } finally {
      signingOut.current = false
      setLoggingOut(false)
    }
  }

  if (window.location.pathname === '/verify-email') return <VerifyEmailScreen />
  if (restoring) return <p role="status">Verificando sua sessão...</p>
  if (error && !session) {
    return <div role="alert">{error} <button type="button" onClick={() => { setRestoring(true); void restore() }}>Tentar novamente</button></div>
  }
  if (!session) {
    return <AuthScreen notice={notice} onLogin={(next) => { generation.current++; setNotice(''); setActionNotice(''); setSession(next) }} />
  }
  return <>
    {error && <div role="alert">{error} <button type="button" disabled={loggingOut} onClick={() => { if (errorAction === 'logout') void signOut(); else void restore(session) }}>Tentar novamente</button></div>}
    {actionNotice && <div role="status">{actionNotice} <button type="button" onClick={() => setActionNotice('')}>Dispensar</button></div>}
    <Dashboard session={session} onSignOut={handleInvalidSession} onLogout={() => void signOut()} loggingOut={loggingOut} />
  </>
}
