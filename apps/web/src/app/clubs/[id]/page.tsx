import { AuthGuard } from "@/components/auth-guard";
import { ClubPage } from "@/components/community/ClubPage";
import { ClubPostFocus } from "@/components/community/PostFocus";

export const dynamic = "force-dynamic";

export default async function ClubRoute({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ channel?: string | string[]; post?: string | string[] }>;
}) {
  const { id } = await params;
  const { channel, post } = await searchParams;
  return (
    <AuthGuard roles={["member", "athlete", "admin"]}>
      {/* ADR-1040: a notification opens one post (`?post=`), also for a guest tagged in it. */}
      {typeof post === "string" ? (
        <ClubPostFocus postId={post} />
      ) : (
        <ClubPage clubId={id} channelId={typeof channel === "string" ? channel : null} />
      )}
    </AuthGuard>
  );
}
