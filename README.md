README
# Asamblea UAM Lerma — Anonymous & Auditable Student Voting System

A zero-budget, serverless online voting platform built for the **Universidad Autónoma Metropolitana (UAM) Unidad Lerma** student assembly (designed to scale across 600–1,800+ students). It guarantees institutional access control, strict ballot secrecy via decoupled database tables, bot mitigation, and full post-election auditability—wrapped in a brutalist, high-contrast **punk/fanzine** UI.

**Live Production URL:** [https://asamblea.jfdev.xyz](https://asamblea.jfdev.xyz)

---

## Architecture & Tech Stack

```text
┌─────────────────────────┐       ┌──────────────────────────────────────────────┐
│   Student Browser       │       │              Cloudflare Edge                 │
│  (HTML5 / Brutalist CSS │──────▶│  • Cloudflare Pages (Static Hosting & CI/CD) │
│   & Vanilla JavaScript) │       │  • Cloudflare Turnstile (Bot Protection)     │
└────────────┬────────────┘       └──────────────────────────────────────────────┘
             │
             ▼ (JWT + OTP Auth & RPC Calls)
┌────────────────────────────────────────────────────────────────────────────────┐
│                        Supabase Backend (PostgreSQL)                           │
│                                                                                │
│  1. Auth & Domain Gatekeeper                                                   │
│     • Regex enforcement: ^[0-9]{10}@correo\.ler\.uam\.mx$                      │
│     • 8-digit OTP delivery via Brevo SMTP (DKIM/DMARC verified on jfdev.xyz)   │
│                                                                                │
│  2. Decoupled Secret Ballot Engine (SECURITY DEFINER + RLS)                    │
│     ┌─────────────────────────┐          ┌──────────────────────────────────┐  │
│     │     vote_receipts       │    ≠     │             ballots              │  │
│     │ (user_id + motion_id)   │ (No FK!) │ (motion_id + choice + timestamp) │  │
│     │ -> Attendance & Quorum  │          │ -> 100% Anonymous Vote Tally     │  │
│     └─────────────────────────┘          └──────────────────────────────────┘  │
└────────────────────────────────────────────────────────────────────────────────┘
Frontend: Semantic HTML5, custom CSS3 (fanzine/brutalist design system with asphalt backgrounds, paper-card surfaces, and zero heavy JS frameworks), and Vanilla JavaScript.

Hosting & Security Edge: Cloudflare Pages (auto-deployed from main) + Cloudflare Turnstile CAPTCHA verification.

Backend & Database: Supabase (PostgreSQL 15+, Supabase Auth OTP, Row-Level Security policies, and atomic PL/pgSQL RPC functions).

Transactional Email: Brevo SMTP relay authenticated with SPF, DKIM, and DMARC records on jfdev.xyz.

Core Security & Transparency Guarantees
Institutional Domain Restriction:
Authentication validates email syntax both on the client and at the database trigger/function layer using strict regex (^[0-9]{10}@correo\.ler\.uam\.mx$), preventing external accounts or non-student aliases from requesting OTP tokens.

Cryptographic & Relational Vote Decoupling:
When a student submits a vote via the cast_secret_vote RPC function, two independent records are written inside a single atomic transaction:

public.vote_receipts logs (motion_id, user_id, voted_at) with a UNIQUE (motion_id, user_id) constraint to prevent double voting and verify assembly quorum.

public.ballots logs (id, motion_id, choice, cast_at) without any foreign key or reference to user_id. Even with direct database access, it is mathematically impossible to link a student ID to their ballot choice.

Zero Direct Write Access (Strict RLS):

ballots and vote_receipts have Row-Level Security enabled with no INSERT, UPDATE, or DELETE policies exposed to anon or authenticated roles (including admins).

Mutations only occur through controlled SECURITY DEFINER stored procedures after validating JWT claims and active motion status (is_open = true).

Public Auditability & Quorum Verification:

At the close of any motion, scrutineers can verify 1:1 integrity (COUNT(*) FROM vote_receipts == COUNT(*) FROM ballots) and export raw anonymized ballot logs to CSV for public scrutiny.

Repository Structure
Plaintext
├── index.html      # Single-page voting interface & hidden ?admin=1 control panel
├── styles.css      # Brutalist/fanzine responsive stylesheet
├── schema.sql      # Complete PostgreSQL schema, RLS policies, and RPC functions
└── README.md       # System architecture and security documentation
Resumen en Español
Plataforma de votación estudiantil en línea, gratuita y serverless, desarrollada para la asamblea estudiantil de la UAM Unidad Lerma (capacidad de 600 a 1,800+ estudiantes).

Control de acceso institucional: Solo permite el ingreso mediante códigos OTP de 8 dígitos enviados a matrículas válidas (^[0-9]{10}@correo.ler.uam.mx$), protegidas con Cloudflare Turnstile.

Secreto absoluto del voto: La función atómica cast_secret_vote separa la asistencia (vote_receipts, que evita votos dobles y valida quórum) de la urna (ballots, que guarda únicamente la opción elegida sin user_id ni relación alguna con el alumno).

Auditabilidad: Al cierre de cada moción se puede comprobar la correspondencia exacta 1 a 1 entre participantes y boletas emitidas, además de exportar los resultados en CSV.

Author: Josué Eder Fernández Hernández — Computer & Telecommunications Engineering Student at UAM Lerma | GitHub