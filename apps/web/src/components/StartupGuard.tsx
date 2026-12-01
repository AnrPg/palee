import { getTranslations } from "next-intl/server";

import {
  MINIMUM_BROWSERS,
  STARTUP_COPY_KEYS,
  startupGuardScript,
  type StartupCopyKey,
} from "@/lib/startup-guard/startup-guard";

/** ADR-881: where the guard reports a start that failed (Phoenix, same origin). */
export const STARTUP_REPORT_PATH = "/api/startup-reports";

async function startupCopy(): Promise<Record<StartupCopyKey, string>> {
  const t = await getTranslations("StartupFailure");
  // Raw: the guard fills the {placeholders} itself, from what it detects.
  return Object.fromEntries(STARTUP_COPY_KEYS.map((key) => [key, String(t.raw(key))])) as Record<
    StartupCopyKey,
    string
  >;
}

/**
 * ADR-881: the start-up guard, first in <head>. The copy comes with the page,
 * already in the person's language, so the message needs none of the scripts
 * that may have failed.
 */
export async function StartupGuardScript({ nonce }: { nonce?: string }) {
  const script = startupGuardScript({
    copy: await startupCopy(),
    min: MINIMUM_BROWSERS,
    report: STARTUP_REPORT_PATH,
    // The same address as Εγώ › Βοήθεια (HelpPage).
    supportEmail: process.env.NEXT_PUBLIC_SUPPORT_EMAIL?.trim() || "support@palee.app",
  });
  return <script nonce={nonce} suppressHydrationWarning dangerouslySetInnerHTML={{ __html: script }} />;
}

/** ADR-881: JavaScript turned off. Plain HTML: nothing else can run. */
export async function StartupNoscript() {
  const t = await getTranslations("StartupFailure");
  return (
    <noscript>
      {/* A whole page, not an error notice: its heading names it. The top of
          the layer scale (ADR-177) covers the app that cannot start. */}
      <section
        aria-labelledby="startup-noscript-title"
        style={{
          position: "fixed",
          inset: 0,
          zIndex: "var(--z-toast)",
          overflow: "auto",
          background: "var(--bg)",
          color: "var(--text)",
          padding: "24px 16px",
        }}
      >
        <div
          style={{
            maxWidth: "30rem",
            margin: "8vh auto 0",
            padding: 24,
            borderRadius: 24,
            background: "var(--panel)",
            border: "1px solid var(--border)",
          }}
        >
          <p style={{ margin: "0 0 16px", fontWeight: 800, color: "var(--primary)" }}>{t("brand")}</p>
          <h1 id="startup-noscript-title" style={{ margin: "0 0 10px", fontSize: 21, lineHeight: 1.3 }}>{t("noscriptTitle")}</h1>
          <p style={{ margin: "0 0 12px", color: "var(--text-soft)" }}>{t("noscriptBody")}</p>
          <ul style={{ margin: 0, paddingInlineStart: 20, color: "var(--text-soft)", lineHeight: 1.5 }}>
            <li>{t("noscriptIos")}</li>
            <li>{t("noscriptChrome")}</li>
            <li>{t("noscriptSafariMac")}</li>
            <li>{t("noscriptFirefox")}</li>
          </ul>
        </div>
      </section>
    </noscript>
  );
}
