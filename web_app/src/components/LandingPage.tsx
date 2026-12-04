import React, { useEffect, useRef, useState } from 'react';
import {
  ArrowDownRight,
  ArrowRight,
  Check,
  FileSearch,
  Image as ImageIcon,
  Infinity,
  Menu,
  ScanLine,
  Search,
  ShieldAlert,
  Video,
  X,
} from 'lucide-react';
import { AppView, UserProfile } from '../types/forensics';
import reviewDeskPhoto from '../assets/editorial-review-desk.webp';

interface LandingPageProps {
  currentUser: UserProfile | null;
  onNavigateView: (view: AppView) => void;
}

const navLinks = [
  { label: 'Methods', href: '#pipelines' },
  { label: 'Review tools', href: '#review-tools' },
  { label: 'Model limits', href: '#benchmarks' },
  { label: 'Guidelines', href: '#guidelines' },
];

const reviewPaths = [
  { index: '01', label: 'MEDIA', title: 'Photo & video', icon: ScanLine, note: 'Inspect image and video signals.' },
  { index: '02', label: 'CONTEXT', title: 'Claim reviews', icon: FileSearch, note: 'Find matching publisher sources.' },
  { index: '03', label: 'REPUTATION', title: 'Public URLs', icon: ShieldAlert, note: 'Check configured threat lists.' },
];

export const LandingPage: React.FC<LandingPageProps> = ({ currentUser, onNavigateView }) => {
  const [menuOpen, setMenuOpen] = useState(false);
  const menuButtonRef = useRef<HTMLButtonElement>(null);
  const enterWorkspace = () => onNavigateView(currentUser ? 'dashboard' : 'login');
  const createAccount = () => onNavigateView('signup');

  useEffect(() => {
    if (!menuOpen) return;
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        setMenuOpen(false);
        menuButtonRef.current?.focus();
      }
    };
    window.addEventListener('keydown', closeOnEscape);
    return () => window.removeEventListener('keydown', closeOnEscape);
  }, [menuOpen]);

  return (
    <div className="marketing-theme landing-page min-h-screen">
      <header className="landing-header sticky top-0 z-40">
        <div className="landing-container flex items-center justify-between gap-5 py-4">
          <a href="#hero" className="landing-wordmark" aria-label="DeepShield home">
            <span className="landing-mark"><Infinity size={19} strokeWidth={1.8} /></span>
            <span>DeepShield</span>
          </a>

          <nav aria-label="Main navigation" className="landing-nav hidden items-center gap-1 md:flex">
            {navLinks.map((link) => <a key={link.href} href={link.href}>{link.label}</a>)}
          </nav>

          <div className="hidden items-center gap-5 md:flex">
            {currentUser ? <button type="button" onClick={enterWorkspace} className="landing-header-link">Open workspace</button> : <>
              <button type="button" onClick={() => onNavigateView('login')} className="landing-header-link">Sign in</button>
              <button type="button" onClick={createAccount} className="landing-small-cta">Create account <ArrowRight size={14} /></button>
            </>}
          </div>

          <button ref={menuButtonRef} type="button" onClick={() => setMenuOpen((open) => !open)} aria-expanded={menuOpen} aria-controls="mobile-navigation" aria-label={menuOpen ? 'Close navigation menu' : 'Open navigation menu'} className="landing-menu-button md:hidden">
            {menuOpen ? <X size={19} /> : <Menu size={19} />}
          </button>
        </div>
        <nav id="mobile-navigation" aria-label="Mobile navigation" className={`${menuOpen ? 'grid' : 'hidden'} landing-mobile-nav gap-1 md:hidden`}>
          {navLinks.map((link) => <a key={link.href} href={link.href} onClick={() => setMenuOpen(false)}>{link.label}</a>)}
          <div className="mt-2 grid grid-cols-2 gap-2 border-t border-[var(--landing-line)] pt-3">
            {currentUser ? <button type="button" onClick={() => { setMenuOpen(false); enterWorkspace(); }} className="landing-small-cta col-span-2 justify-center">Open workspace <ArrowRight size={14} /></button> : <>
              <button type="button" onClick={() => { setMenuOpen(false); onNavigateView('login'); }} className="landing-mobile-secondary">Sign in</button>
              <button type="button" onClick={() => { setMenuOpen(false); createAccount(); }} className="landing-small-cta justify-center">Create account</button>
            </>}
          </div>
        </nav>
      </header>

      <main>
        <section id="hero" className="editorial-hero">
          <div className="landing-container hero-layout">
            <div className="editorial-copy order-1 lg:order-2">
              <p className="landing-kicker"><span className="kicker-line" /> Media integrity workspace <span className="kicker-index">01 / 04</span></p>
              <h1>Review the signal.<br /><em>Keep the context.</em></h1>
              <p className="editorial-lede">Analyze image and video signals, find published claim reviews, and check public URLs—all in one careful review workflow.</p>
              <div className="editorial-actions">
                <button type="button" onClick={enterWorkspace} className="landing-primary-cta">{currentUser ? 'Open workspace' : 'Start a review'} <ArrowRight size={17} /></button>
                {!currentUser && <button type="button" onClick={createAccount} className="landing-text-cta">Create an account <ArrowDownRight size={17} /></button>}
              </div>
              <div className="hero-capabilities" aria-label="Review capabilities">
                <span><Check size={14} /> Image + video</span>
                <span><Check size={14} /> Claims + sources</span>
                <span><Check size={14} /> URL reputation</span>
              </div>
            </div>

            <figure className="editorial-photo-panel order-2 lg:order-1">
              <img src={reviewDeskPhoto} alt="An analyst reviews a printed photograph and source notes at a media desk" className="editorial-photo" />
              <div className="editorial-photo-shade" />
              <figcaption className="editorial-photo-caption">
                <span>FIELD NOTE / 01</span>
                <span>Pause at the source.</span>
              </figcaption>
              <span className="photo-corner-mark" aria-hidden="true">DS—01</span>
            </figure>
          </div>
        </section>

        <section id="review-tools" className="review-path-section">
          <div className="landing-container">
            <div className="review-path-intro">
              <div><p className="section-kicker">Start with the material</p><h2>One workspace. Three ways in.</h2></div>
              <p>Choose a path to continue in your review workspace.</p>
            </div>
            <div className="review-path-grid">
              {reviewPaths.map(({ index, label, title, icon: Icon, note }) => (
                <button type="button" key={index} onClick={enterWorkspace} className="review-path-link">
                  <span className="review-path-top"><span>{index} / {label}</span><Icon size={18} strokeWidth={1.7} /></span>
                  <span className="review-path-title">{title}<ArrowRight size={17} /></span>
                  <span className="review-path-note">{note}</span>
                </button>
              ))}
            </div>
          </div>
        </section>

        <section id="pipelines" className="method-section">
          <div className="landing-container">
            <div className="method-heading">
              <div><p className="section-kicker">How the review is organized</p><h2>Different media needs<br />different checks.</h2></div>
              <p>DeepShield keeps analysis paths distinct and reports readiness from the connected backend. A result is easier to interpret when you know what produced it.</p>
            </div>
            <div className="method-grid">
              <article className="method-card method-card-photo">
                <span className="method-index">01</span>
                <span className="method-icon"><ImageIcon size={21} strokeWidth={1.7} /></span>
                <p className="method-label">Photo signals</p>
                <h3>Whole image plus face crops</h3>
                <p className="method-description">The photo route checks whole-image AI-generation signals and separately analyzes detected face crops for manipulation signals.</p>
              </article>
              <article className="method-card method-card-model">
                <span className="method-index">02</span>
                <span className="method-icon"><ScanLine size={21} strokeWidth={1.7} /></span>
                <p className="method-label">Custom image model</p>
                <h3>FaceForensics++ EfficientNet-B0</h3>
                <p className="method-description">A separate detector uses the configured trained artifact. It is not the same model as the photo-signals route.</p>
              </article>
              <article className="method-card method-card-video">
                <span className="method-index">03</span>
                <span className="method-icon"><Video size={21} strokeWidth={1.7} /></span>
                <p className="method-label">Video estimate</p>
                <h3>Sampled frame review</h3>
                <p className="method-description">The video route samples frames and aggregates image scores; it does not use a temporal motion model.</p>
              </article>
            </div>
          </div>
        </section>

        <section className="context-section">
          <div className="landing-container context-layout">
            <div className="context-copy">
              <p className="section-kicker">More context for the reviewer</p>
              <h2>One file is rarely the whole story.</h2>
              <p>Use published references and reputation data as separate context alongside media signals.</p>
            </div>
            <div className="context-list">
              <article className="context-item">
                <span className="context-item-index">A</span>
                <div><Search size={18} strokeWidth={1.7} /><h3>Published claim reviews</h3><p>Searches prior publisher fact-checks and returns matching wording, ratings, and citations. It does not independently verify a claim.</p></div>
                <button type="button" onClick={enterWorkspace} aria-label="Open claim reviews in workspace"><ArrowRight size={18} /></button>
              </article>
              <article className="context-item">
                <span className="context-item-index">B</span>
                <div><ShieldAlert size={18} strokeWidth={1.7} /><h3>URL threat-list lookup</h3><p>Checks a submitted public URL against configured threat lists. A match is a warning; no match is not a safety guarantee.</p></div>
                <button type="button" onClick={enterWorkspace} aria-label="Open URL review in workspace"><ArrowRight size={18} /></button>
              </article>
              <p className="provider-note">These checks require server-configured providers. An unavailable service is shown as unavailable.</p>
            </div>
          </div>
        </section>

        <section id="benchmarks" className="limits-section">
          <div className="landing-container limits-layout">
            <div className="limits-heading">
              <p className="section-kicker">Model notes</p>
              <h2>A score is a signal.<br /><em>Not a verdict.</em></h2>
              <p>The workspace reports live model readiness and the outputs returned for each submitted item. Scores are not calibrated probabilities or proof of authenticity.</p>
            </div>
            <div className="limits-list">
              <article><span>01</span><div><h3>Model availability</h3><p>Results depend on the configured service and the submitted media.</p></div></article>
              <article><span>02</span><div><h3>Dataset limits</h3><p>Performance on known datasets may not transfer to unfamiliar media.</p></div></article>
              <article><span>03</span><div><h3>Independent context</h3><p>Compare outputs with sources, provenance, and other evidence.</p></div></article>
            </div>
          </div>
        </section>

        <section id="guidelines" className="guidelines-section">
          <div className="landing-container guidelines-content">
            <div><p className="section-kicker">Review, then verify</p><h2>Let signals start the conversation.</h2><p>Use model outputs to guide a closer look. Check source context and independent evidence before acting on a conclusion.</p></div>
            <button type="button" onClick={enterWorkspace} className="landing-primary-cta">Open the workspace <ArrowRight size={17} /></button>
          </div>
        </section>
      </main>

      <footer className="landing-footer">
        <div className="landing-container footer-content">
          <a href="#hero" className="landing-wordmark"><span className="landing-mark"><Infinity size={18} /></span><span>DeepShield</span></a>
          <span>Media, claims, and URL review</span>
          <button type="button" onClick={() => onNavigateView('login')}>Analyst sign in <ArrowRight size={14} /></button>
        </div>
      </footer>
    </div>
  );
};
