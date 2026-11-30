self.addEventListener("message", (event) => {
  if (event.data?.type === "palee:push-config" && typeof event.data.vapidPublicKey === "string") {
    event.waitUntil(cachePushConfig(event.data.vapidPublicKey));
  }
});

self.addEventListener("push", (event) => {
  const data = event.data?.json() ?? {};
  const notificationId = data.notification_id ?? null;
  const buttons = pushButtons(data);

  event.waitUntil(
    self.registration.showNotification(data.title ?? "Palee", {
      body: data.body ?? "",
      lang: data.locale ?? "en",
      dir: data.locale === "ar" || data.locale === "he" ? "rtl" : "ltr",
      icon: "/globe.svg",
      badge: "/globe.svg",
      data: {
        url: data.url,
        notification_id: notificationId,
        locale: data.locale ?? "en",
        ...(buttons.length ? { action_token: data.action_token } : {}),
      },
      ...(buttons.length ? { actions: buttons } : {}),
      // ADR-600: similar notifications share a tag, so the newest replaces
      // the earlier one of its stack quietly instead of adding another.
      // ADR-850: a notification with buttons always has one, so the answer
      // to a button replaces it.
      ...(typeof data.tag === "string" && data.tag
        ? { tag: data.tag, renotify: false }
        : buttons.length && notificationId
          ? { tag: `palee-${notificationId}`, renotify: false }
          : {}),
    }),
  );
});

// ADR-850 «Πριν & μετά το τμήμα»: buttons on the notification (the phone
// shows them on the lock screen too). A browser shows only so many
// (`Notification.maxActions`; Chrome shows 2). The three faces of «Πώς πήγε;»
// then keep the two ends (😕 Δύσκολα, 🔥 Τέλεια, ANR 2026-11-30) and a tap on
// the notification opens all three; any other set that does not fit shows
// none and a tap opens Palee, so a choice is never cut in half.
function pushButtons(data) {
  const actions = (Array.isArray(data.actions) ? data.actions : [])
    .filter((item) => item && typeof item.action === "string" && typeof item.title === "string")
    .map((item) => ({ action: item.action, title: item.title }));
  if (!actions.length || typeof data.action_token !== "string") return [];

  const max = typeof Notification !== "undefined" && Notification.maxActions;
  if (typeof max !== "number" || max >= actions.length) return actions;
  if (max >= 2 && actions.every((item) => item.action.startsWith("feel:"))) {
    return [actions[0], actions[actions.length - 1]];
  }
  return [];
}

self.addEventListener("pushsubscriptionchange", (event) => {
  event.waitUntil(handlePushSubscriptionChange());
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const data = event.notification.data ?? {};

  if (event.action && event.action !== "write" && typeof data.action_token === "string") {
    event.waitUntil(answerButton(event.notification, event.action));
    return;
  }

  event.waitUntil(handleNotificationClick(data));
});

// ADR-850: a button answered without opening Palee. The server does what
// the button says for the seat the token names and tells what to show next,
// which replaces the notification (same tag). Anything that fails opens
// Palee where the person can do it themselves.
async function answerButton(notification, action) {
  const data = notification.data ?? {};

  try {
    const response = await fetch("/api/public/class-moments/actions", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      credentials: "omit",
      body: JSON.stringify({
        token: data.action_token,
        action,
        notification_id: data.notification_id || null,
      }),
    });

    if (!response.ok) throw new Error(`class moment ${response.status}`);
    const next = await response.json();
    const buttons = pushButtons({ actions: next.actions, action_token: data.action_token });

    await self.registration.showNotification(next.title ?? "Palee", {
      body: next.body ?? "",
      lang: data.locale ?? "en",
      dir: data.locale === "ar" || data.locale === "he" ? "rtl" : "ltr",
      icon: "/globe.svg",
      badge: "/globe.svg",
      tag: notification.tag || undefined,
      renotify: false,
      silent: true,
      data: {
        url: next.url || data.url,
        notification_id: data.notification_id ?? null,
        locale: data.locale ?? "en",
        ...(buttons.length ? { action_token: data.action_token } : {}),
      },
      ...(buttons.length ? { actions: buttons } : {}),
    });
  } catch {
    await handleNotificationClick(data);
  }
}

async function handleNotificationClick(data) {
  const url = data.url || "/";
  const notificationId = data.notification_id || null;

  if (notificationId) {
    await broadcastToClients({ type: "palee:notification-clicked", notificationId, url });
  }

  await clients.openWindow(url);
}

const PUSH_CONFIG_CACHE = "palee-push-config-v1";
const PUSH_CONFIG_REQUEST = "/__palee_push_config__";

function base64UrlToUint8Array(value) {
  const padding = "=".repeat((4 - (value.length % 4)) % 4);
  const base64 = (value + padding).replace(/-/g, "+").replace(/_/g, "/");
  const raw = atob(base64);
  const output = new Uint8Array(raw.length);

  for (let index = 0; index < raw.length; index += 1) {
    output[index] = raw.charCodeAt(index);
  }

  return output;
}

async function cachePushConfig(vapidPublicKey) {
  const cache = await caches.open(PUSH_CONFIG_CACHE);
  await cache.put(
    PUSH_CONFIG_REQUEST,
    new Response(JSON.stringify({ vapidPublicKey }), {
      headers: { "Content-Type": "application/json" },
    }),
  );
}

async function readPushConfig() {
  const cache = await caches.open(PUSH_CONFIG_CACHE);
  const response = await cache.match(PUSH_CONFIG_REQUEST);

  if (!response) {
    return null;
  }

  try {
    return await response.json();
  } catch {
    return null;
  }
}

async function broadcastToClients(message) {
  const windowClients = await clients.matchAll({ type: "window", includeUncontrolled: true });

  windowClients.forEach((client) => {
    client.postMessage(message);
  });
}

async function handlePushSubscriptionChange() {
  const config = await readPushConfig();

  if (!config?.vapidPublicKey) {
    await broadcastToClients({ type: "palee:push-subscription-stale" });
    return;
  }

  try {
    await self.registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: base64UrlToUint8Array(config.vapidPublicKey),
    });

    await broadcastToClients({ type: "palee:push-subscription-updated" });
  } catch {
    await broadcastToClients({ type: "palee:push-subscription-stale" });
  }
}
