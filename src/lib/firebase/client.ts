import { initializeApp, getApps, getApp, type FirebaseApp } from 'firebase/app'
import { getFirestore, type Firestore } from 'firebase/firestore'
import { getAuth, type Auth } from 'firebase/auth'

// Browser-side Firebase. The data layer is being migrated off Supabase
// onto the ISOLATED 'whatsapp' database on the shared androidbilling-f801b
// project — never EazePOS's (default) DB. Most data access is server-side
// (Admin SDK, see ./admin.ts); the browser client exists for the realtime
// inbox (onSnapshot) and Firebase Auth. See
// docs/SUPABASE-TO-FIREBASE-REPLATFORM.md.
const WHATSAPP_DB_ID = 'whatsapp'

const firebaseConfig = {
  apiKey: process.env.NEXT_PUBLIC_FIREBASE_API_KEY!,
  authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN!,
  projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID!,
  storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET,
  messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID,
  appId: process.env.NEXT_PUBLIC_FIREBASE_APP_ID!,
}

// Singleton app — initializeApp twice in the browser throws.
function getFirebaseApp(): FirebaseApp {
  return getApps().length ? getApp() : initializeApp(firebaseConfig)
}

let db: Firestore | undefined
let auth: Auth | undefined

// Firestore handle bound to the named 'whatsapp' database (the second arg
// is the databaseId — omitting it would target '(default)', i.e. EazePOS).
export function getDb(): Firestore {
  if (!db) db = getFirestore(getFirebaseApp(), WHATSAPP_DB_ID)
  return db
}

export function getFirebaseAuth(): Auth {
  if (!auth) auth = getAuth(getFirebaseApp())
  return auth
}
