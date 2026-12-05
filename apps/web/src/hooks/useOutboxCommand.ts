"use client";

import { useCallback } from "react";

import { currentOrganizationSlug } from "@/api/client";
import { useSession } from "@/components/session-provider";
import { getOutboxCommandAdapter } from "@/lib/offline-command-adapters";
import { celebrate, celebrationForCommand } from "@/lib/motion/celebrations";
import {
  defaultCommandStore,
  submitOutboxCommand,
  type OutboxCommandKind,
  type SubmitCommandResult,
} from "@/lib/offline-command-outbox";

/**
 * Submits one of the explicitly registered ADR-120 commands through the
 * durable device outbox, pinned to the current user and organization.
 */
export function useOutboxCommand() {
  const { tokens, currentUser } = useSession();
  const token = tokens?.access_token ?? null;
  const userId = currentUser?.id ?? null;

  return useCallback(
    async <Result, Payload>(
      kind: OutboxCommandKind,
      payload: Payload,
    ): Promise<SubmitCommandResult<Result>> => {
      if (!token) throw new Error("missing_session");

      const outcome = await submitOutboxCommand<Result, Payload>({
        token,
        // Without a resolved user there is no safe owner for a durable record:
        // send directly instead of queuing.
        ownerUserId: userId ?? "",
        organizationSlug: currentOrganizationSlug(token),
        kind,
        payload,
        lookup: getOutboxCommandAdapter,
        store: userId ? defaultCommandStore() : null,
      });
      // Palee motion: a person's own success is cheered once it reached the
      // server (a queued command waits for that).
      if (outcome.status === "delivered") {
        const celebration = celebrationForCommand(kind);
        if (celebration) celebrate(celebration);
      }
      return outcome;
    },
    [token, userId],
  );
}
