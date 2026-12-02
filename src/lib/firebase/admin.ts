import 'server-only'
import {
  getApps,
  initializeApp,
  cert,
  applicationDefault,
  type App,
} from 'firebase-admin/app'
import { getFirestore, type Firestore } from 'firebase-admin/firestore'
import { getAuth, type Auth } from 'firebase-admin/auth'

// Server-side Firebase Admin. This is the workhorse of the data layer —
// it BYPASSES Firestore security rules (the equivalent of Supabase's
// service-role key), so all server routes / actions read & write through
// it. Bound to the ISOLATED 'whatsapp' database on androidbilling-f801b,
// never EazePOS's (default) DB.
const WHATSAPP_DB_ID = 'whatsapp'
const ADMIN_APP_NAME = 'wacrm-admin'

// Credential resolution, in order:
//   1. FIREBASE_SERVICE_ACCOUNT — the service-account JSON pasted into an
//      env var (works on Hostinger hPanel / Vercel where there's no file).
//   2. GOOGLE_APPLICATION_CREDENTIALS / Application Default Credentials.
function loadCredential() {
  const raw = process.env.FIREBASE_SERVICE_ACCOUNT
  if (raw) {
    const parsed = JSON.parse(raw)
    // Keys pasted through an env var usually have literal "\n" escapes.
    if (parsed.private_key) {
      parsed.private_key = parsed.private_key.replace(/\\n/g, '\n')
    }
    return cert(parsed)
  }
  return applicationDefault()
}

// Named app so this never collides with any other Admin app in-process.
function getAdminApp(): App {
  const existing = getApps().find((a) => a.name === ADMIN_APP_NAME)
  if (existing) return existing
  return initializeApp(
    {
      credential: loadCredential(),
      projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID,
    },
    ADMIN_APP_NAME
  )
}

let adminDb: Firestore | undefined
let adminAuth: Auth | undefined

export function getAdminDb(): Firestore {
  if (!adminDb) adminDb = getFirestore(getAdminApp(), WHATSAPP_DB_ID)
  return adminDb
}

export function getAdminAuth(): Auth {
  if (!adminAuth) adminAuth = getAuth(getAdminApp())
  return adminAuth
}
