import React, { useState } from 'react';
import { AlertCircle, ArrowLeft, ArrowRight, Infinity, Lock, Mail, User } from 'lucide-react';
import { AppView, UserProfile } from '../types/forensics';
import reviewDeskPhoto from '../assets/editorial-review-desk.webp';

interface AuthPortalProps {
  initialMode: 'login' | 'signup';
  onAuthenticate: (session: { access_token: string; user: UserProfile }) => void;
  onNavigateView: (view: AppView) => void;
}

function responseMessage(payload: unknown): string {
  if (!payload || typeof payload !== 'object') return 'The request could not be completed.';
  const value = payload as Record<string, unknown>;
  const message = value.detail || value.error;
  if (typeof message === 'string') return message;
  if (Array.isArray(message)) {
    return message.map((item) => item && typeof item === 'object' && 'msg' in item ? String(item.msg) : String(item)).join(' ');
  }
  return 'The request could not be completed.';
}

export const AuthPortal: React.FC<AuthPortalProps> = ({ initialMode, onAuthenticate, onNavigateView }) => {
  const [mode, setMode] = useState<'login' | 'signup'>(initialMode);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [fullName, setFullName] = useState('');
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    setErrorMsg(null);
    if (!email.trim() || !email.includes('@')) {
      setErrorMsg('Enter a valid email address.');
      return;
    }
    if (password.length < 8 || password.length > 128) {
      setErrorMsg('Password must be between 8 and 128 characters.');
      return;
    }
    if (mode === 'signup' && !fullName.trim()) {
      setErrorMsg('Enter your name to create an account.');
      return;
    }

    setSubmitting(true);
    try {
      const response = await fetch(`/api/v1/auth/${mode === 'signup' ? 'register' : 'login'}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: email.trim(),
          password,
          ...(mode === 'signup' ? { name: fullName.trim() } : {}),
        }),
      });
      const payload = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(responseMessage(payload));
      const session = payload as { access_token?: string; user?: UserProfile };
      if (!session.access_token || !session.user) throw new Error('The authentication service returned an invalid session.');
      onAuthenticate({ access_token: session.access_token, user: session.user });
    } catch (error) {
      setErrorMsg(error instanceof Error ? error.message : 'Could not connect to the authentication service.');
    } finally {
      setSubmitting(false);
    }
  };

  const changeMode = (nextMode: 'login' | 'signup') => {
    setMode(nextMode);
    setErrorMsg(null);
  };

  return (
    <div className="auth-theme auth-page min-h-screen w-full">
      <header className="auth-header">
        <button onClick={() => onNavigateView('landing')} className="auth-wordmark" type="button" aria-label="DeepShield home">
          <span className="auth-mark"><Infinity size={19} strokeWidth={1.8} /></span>
          <span>DeepShield</span>
        </button>
        <button onClick={() => onNavigateView('landing')} className="auth-back-link" type="button">
          <ArrowLeft size={15} /> Back to website
        </button>
      </header>

      <main className="auth-layout">
        <section className="auth-intro">
          <p className="section-kicker">Analyst access <span>·</span> Secure workspace</p>
          <h1>Keep the evidence<br /><em>in context.</em></h1>
          <p className="auth-lede">Sign in to review media analysis, saved account history, publisher references, and URL checks in one place.</p>
          <figure className="auth-photo-panel">
            <img src={reviewDeskPhoto} alt="An analyst reviewing a printed photograph and source notes" />
            <figcaption><span>REVIEW PRINCIPLE / 01</span><span>Start with the source.</span></figcaption>
          </figure>
          <div className="auth-assurances">
            <p><Lock size={15} /> Your account and saved reviews stay together.</p>
            <p><AlertCircle size={15} /> Model scores are signals, not proof.</p>
          </div>
        </section>

        <section className="auth-form-panel" aria-labelledby="auth-heading">
          <div className="auth-form-kicker">DeepShield account</div>
          <div className="auth-mode-switch" aria-label="Account access type">
            <button type="button" onClick={() => changeMode('login')} aria-pressed={mode === 'login'} className={mode === 'login' ? 'is-active' : ''}>Sign in</button>
            <button type="button" onClick={() => changeMode('signup')} aria-pressed={mode === 'signup'} className={mode === 'signup' ? 'is-active' : ''}>Create account</button>
          </div>

          <div key={mode} className="auth-form-heading">
            <h2 id="auth-heading">{mode === 'login' ? 'Welcome back.' : 'Create your account.'}</h2>
            <p>{mode === 'login' ? 'Continue to your media review workspace.' : 'Set up an account to save your completed reviews.'}</p>
          </div>

          {errorMsg && (
            <div className="auth-error" role="alert">
              <AlertCircle size={16} className="shrink-0" />
              <span>{errorMsg}</span>
            </div>
          )}

          <form onSubmit={handleSubmit} className="auth-form">
            {mode === 'signup' && (
              <div className="auth-field">
                <label htmlFor="fullName">Full name</label>
                <div className="auth-input-wrap">
                  <User size={16} aria-hidden="true" />
                  <input id="fullName" required autoComplete="name" maxLength={80} value={fullName} onChange={(event) => setFullName(event.target.value)} placeholder="Your name" />
                </div>
              </div>
            )}

            <div className="auth-field">
              <label htmlFor="email">Email address</label>
              <div className="auth-input-wrap">
                <Mail size={16} aria-hidden="true" />
                <input id="email" type="email" required autoComplete="email" maxLength={254} value={email} onChange={(event) => setEmail(event.target.value)} placeholder="you@example.com" />
              </div>
            </div>

            <div className="auth-field">
              <label htmlFor="password">Password</label>
              <div className="auth-input-wrap">
                <Lock size={16} aria-hidden="true" />
                <input id="password" type="password" required autoComplete={mode === 'signup' ? 'new-password' : 'current-password'} minLength={8} maxLength={128} value={password} onChange={(event) => setPassword(event.target.value)} placeholder="At least 8 characters" />
              </div>
            </div>

            <button type="submit" disabled={submitting} className="auth-submit">
              <span>{submitting ? 'Please wait…' : mode === 'login' ? 'Sign in to workspace' : 'Create account'}</span>
              <ArrowRight size={16} />
            </button>
          </form>

          <p className="auth-service-note">Account access is handled by the connected DeepShield authentication service.</p>
        </section>
      </main>

      <footer className="auth-footer">DeepShield <span>·</span> Media integrity workspace</footer>
    </div>
  );
};
