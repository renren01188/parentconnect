import { bindings, defineConfig, defineWorker } from "cf/config";

// Mga pangalan lang ng variables ito, walang values.
const SECRETS = [
  "NEXTAUTH_SECRET",
  "NEXTAUTH_URL",
  "NEXT_PUBLIC_SUPABASE_URL",
  "SUPABASE_SERVICE_ROLE_KEY",
  "NEXT_PUBLIC_SUPABASE_ANON_KEY",
  "CRON_SECRET",
  "BREVO_API_KEY",
  "BREVO_FROM_EMAIL",
  "BREVO_FROM_NAME",
  "NEXT_PUBLIC_RECAPTCHA_SITE_KEY",
  "RECAPTCHA_SECRET_KEY",
  "RECAPTCHA_ALLOWED_HOSTNAMES",
  "SMS_PROVIDER",
  "SEMAPHORE_API_KEY",
  "SMS_QUEUE_CRON_SECRET",
  "SEMAPHORE_SENDER_NAME",
  "RFID_TIME_OUT_MIN_DELAY_SECONDS",
  "SUBJECT_TEACHER_TEST_EMAIL",
  "SEMAPHORE_ATTENDANCE_ROUTE",
];

export default defineConfig({
  worker: defineWorker({
    name: "parentconnect",
    entrypoint: "vinext/server/fetch-handler",
    compatibilityDate: "2026-12-11",
    compatibilityFlags: ["nodejs_compat", "nodejs_compat_populate_process_env"],
    assets: {
      htmlHandling: "none",
      notFoundHandling: "none",
      runWorkerFirst: ["/*", "!/_next/static/*", "!/*/_next/static/*"],
    },
    env: {
      ASSETS: bindings.assets(),
      ...Object.fromEntries(SECRETS.map((name) => [name, bindings.secret()])),
    },
  }),
});