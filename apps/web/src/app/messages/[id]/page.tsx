import { AuthGuard } from "@/components/auth-guard";
import { ConversationScreen } from "@/components/conversations/ConversationScreen";

export const dynamic = "force-dynamic";

/** One person conversation (ADR-193 §3) inside the one inbox (ADR-196); `/me/messages/:id` redirects here. */
export default async function ConversationRoute({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ message?: string }>;
}) {
  const { id } = await params;
  // ADR-1090: `?message=<id>` opens the conversation at that message (a search result).
  const { message } = await searchParams;
  return (
    <AuthGuard>
      <ConversationScreen conversationId={id} messageId={typeof message === "string" ? message : null} />
    </AuthGuard>
  );
}
