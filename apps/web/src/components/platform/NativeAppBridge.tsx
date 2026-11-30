"use client";

// ADR-171: glue between the store apps' shell and the web app. Renders
// nothing and does nothing in a browser; inside the app it opens share links
// the OS hands over (universal links / App Links), follows a tapped push to
// its page, and maps Android's back button to the web history.
import { useRouter } from "next/navigation";
import { useEffect, useRef } from "react";
import { useTranslations } from "next-intl";

import { markNotificationClicked } from "@/api/notifications";
import { useSession } from "@/components/session-provider";
import { CLASS_FEELS } from "@/api/class-moments";
import { hasCapability, isNative, nativePlatform } from "@/lib/platform";
import { notificationPath } from "@/lib/platform/app-links";
import { finishCheckout } from "@/lib/platform/checkout";
import { routeDeepLink } from "@/lib/platform/deep-links";
import { nativePushSupported } from "@/lib/platform/native-push";

type Removable = { remove: () => Promise<void> };

export function NativeAppBridge() {
  const router = useRouter();
  const tMoments = useTranslations("ClassMoments");
  const buttonWords = JSON.stringify({
    check_in: tMoments("actions.checkIn"),
    late: tMoments("actions.late"),
    write: tMoments("actions.write"),
    ...Object.fromEntries(CLASS_FEELS.map((feel) => [`feel:${feel.value}`, `${feel.emoji} ${tMoments(`feel.${feel.key}`)}`])),
  });

  // ADR-850: iOS shows a push's buttons with words registered ahead, so the
  // app keeps them in the person's language.
  useEffect(() => {
    if (!hasCapability("pushButtons")) return;
    void (async () => {
      const { registerPlugin } = await import("@capacitor/core");
      const plugin = registerPlugin<{ setActionTitles: (options: { titles: Record<string, string> }) => Promise<void> }>(
        "PaleeNotifications",
      );
      await plugin.setActionTitles({ titles: JSON.parse(buttonWords) as Record<string, string> });
    })().catch(() => undefined);
  }, [buttonWords]);
  const { tokens } = useSession();
  const accessToken = useRef<string | null>(null);

  useEffect(() => {
    accessToken.current = tokens?.access_token ?? null;
  }, [tokens?.access_token]);

  useEffect(() => {
    if (!isNative()) return;
    const root = document.documentElement;
    root.dataset.platform = nativePlatform() ?? "native";

    let disposed = false;
    const handles: Removable[] = [];
    const keep = (handle: Removable) => {
      if (disposed) void handle.remove();
      else handles.push(handle);
    };

    void (async () => {
      const { App } = await import("@capacitor/app");

      keep(
        await App.addListener("appUrlOpen", ({ url }) => {
          const link = routeDeepLink(url, window.location.origin);
          if (!link) return;
          // ADR-256: back from the provider's checkout page in the in-app browser.
          if (link.kind === "payment_return") void finishCheckout();
          router.push(link.path);
        }),
      );

      keep(
        await App.addListener("backButton", ({ canGoBack }) => {
          if (canGoBack) window.history.back();
          else void App.minimizeApp();
        }),
      );

      if (nativePushSupported()) {
        const { PushNotifications } = await import("@capacitor/push-notifications");
        keep(
          await PushNotifications.addListener("pushNotificationActionPerformed", ({ notification }) => {
            const data = (notification.data ?? {}) as Record<string, unknown>;
            const path = notificationPath(data.url, window.location.origin);
            const token = accessToken.current;
            if (token && typeof data.notification_id === "string") {
              void markNotificationClicked(token, data.notification_id, path).catch(() => undefined);
            }
            if (path) router.push(path);
          }),
        );
      }
    })().catch(() => {
      // An app build without these plugins still works as the plain web app.
    });

    return () => {
      disposed = true;
      for (const handle of handles) void handle.remove();
    };
  }, [router]);

  return null;
}
