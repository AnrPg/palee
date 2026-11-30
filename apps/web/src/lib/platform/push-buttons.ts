// ADR-850: the native notifications plugin keeps the push buttons' words.
type PaleeNotificationsPlugin = { setActionTitles: (options: { titles: Record<string, string> }) => Promise<void> };

/** Hands the push buttons' words, in the person's language, to the native app. */
export async function setPushButtonTitles(titles: Record<string, string>): Promise<void> {
  const { registerPlugin } = await import("@capacitor/core");
  await registerPlugin<PaleeNotificationsPlugin>("PaleeNotifications").setActionTitles({ titles });
}
