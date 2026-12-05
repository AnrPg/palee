"use client";

import { Fragment, useLayoutEffect, useRef, useState } from "react";

import type { TrainingQuote } from "@/api/landing";
import { useUiTranslations } from "@/i18n/ui";

/**
 * Αρχική's opening card: a time-of-day greeting and the gym's quote of the
 * day. Streak and badges live in Ημερολόγιο › Πρόοδος (ADR-137).
 */
export function GreetingCard({
  nickname,
  quote,
  compact = false,
}: {
  nickname: string;
  quote: TrainingQuote | null | undefined;
  /** In Αρχική's narrow left column on wide screens: a smaller quote. */
  compact?: boolean;
}) {
  const i18n = useUiTranslations();

  const [greeting] = useState(() => {
    const h = new Date().getHours();
    const morning = [
      i18n("riseAndGrind3033458") + " " + nickname + i18n("orJustRiseGrindIsOptional8d8c3f6"),
      i18n("theBarbellsMissedYoub43c56d") + " " + nickname + ".",
      i18n("coffeeFirstPrsSecond69f0009") + " " + nickname + i18n("youKnowTheOrderaa2bad9"),
      i18n("theGymCalledItSaidWhereWereYouef08f7d") + " " + nickname + ".",
      i18n("earlyBirdGetsTheGains77f123b") + " " + nickname + i18n("youReAlreadyWinninge6c3cef"),
      i18n("theSunIsUpTheWeightsAreWaiting171ab2a") + " " + nickname + ".",
    ];
    const afternoon = [
      i18n("afternoonSlumpNotOnYourWatchb7a458d") + " " + nickname + ".",
      i18n("lunchWasJustPreWorkout0bddce3") + " " + nickname + i18n("youKnowThatRightf5b4ce7"),
      i18n("halfwayThroughTheDayAndStillGoingStronge7ef8ba") + " " + nickname + ".",
      i18n("theAfternoonBelongsToThoseWhoShowUpfa22611") + " " + nickname + ".",
      i18n("peakPerformanceHoursadbdea7") + " " + nickname + i18n("letSNotWasteThem2bbfea8"),
      i18n("yourFutureSelfWillThankYouForThisb9d7f03") + " " + nickname + ".",
    ];
    const evening = [
      i18n("oneMoreWorkoutBetweenYouAndTheCouch785f7b7") + " " + nickname + ".",
      i18n("trainNowSleepLikeAChampionLater15d2672") + " " + nickname + ".",
      i18n("theDayIsnTOverUntilYouMove57cf5fe") + " " + nickname + ".",
      i18n("eveningEdition5696108") + " " + nickname + i18n("theWeightsAreStillWarm7b8a706"),
      i18n("theBestTimeWasThisMorningTheSecondbc0aef8") + " " + nickname + ".",
      i18n("dedicationLooksGoodOnYou7e7964f") + " " + nickname + ".",
    ];
    const night = [
      i18n("aTrueChampion483d1f4") + " " + nickname + i18n("orAnInsomniacEitherWayLetSGo18a41d1"),
      i18n("everyoneElseIsAsleep3996bf0") + " " + nickname + i18n("thisIsYourMomentce39f71"),
      i18n("nightOwlModeActivatedc6ea0aa") + " " + nickname + i18n("theWeightsDonTJudge5c9cfe5"),
      i18n("canTSleepMightAsWellGetStronger928dcf6") + " " + nickname + ".",
      i18n("midnightHustle3333fcf") + " " + nickname + i18n("respectbf97b93"),
      i18n("theIronNeverSleepsba0aebe") + " " + nickname + i18n("neitherDoYouApparentlyb95a33c"),
    ];
    const pool =
      h >= 5 && h < 12 ? morning :
      h >= 12 && h < 18 ? afternoon :
      h >= 18 && h < 22 ? evening :
      night;
    return pool[Math.floor(Math.random() * pool.length)]!;
  });

  const greetingLines = greetingSentences(greeting);
  const body = quote?.body ?? i18n("yourTrainingIsInMotioncfd94f0");
  // Decided before the first paint (an attribute, no re-render), so the
  // words never flash in and out.
  const wordsRef = useRef<HTMLParagraphElement | null>(null);
  useLayoutEffect(() => {
    let store: Storage | null = null;
    try {
      store = window.localStorage;
    } catch {
      store = null;
    }
    const now = new Date();
    const today = `${now.getFullYear()}-${now.getMonth() + 1}-${now.getDate()}`;
    if (firstQuoteToday(store, today)) wordsRef.current?.setAttribute("data-reveal", "");
  }, []);

  return (
    <section className="rounded-3xl p-5" style={{ background: "var(--panel)", border: "1px solid var(--border)" }}>
      {/* Welcome */}
      <p className="text-sm font-semibold leading-relaxed" style={{ color: "var(--muted)" }}>
        {greetingLines.map((line, i) => (
          <span key={i} className="block">{line}</span>
        ))}
      </p>

      {/* Quote: ANR's «Αφίσα» (2026-12-05). The whole quote always shows; a dark
          card in every theme (data-surface="deep"), the first words in Spark,
          an italic serif, and the words arrive one by one once a day. */}
      <blockquote data-surface="deep" className="quote-poster mt-4" data-testid="quote-of-the-day">
        <span
          className="inline-block rounded-full px-2.5 py-0.5 text-[11px] font-extrabold"
          style={{ background: "var(--spark)", color: "var(--spark-contrast)" }}
        >
          {i18n("quoteOfTheDayTag")}
        </span>
        <p ref={wordsRef} className={`quote-poster-text mt-2 ${compact ? "text-base" : "text-lg sm:text-xl"} leading-snug [overflow-wrap:anywhere]`}>
          {quoteWords(body).map((word, index) => (
            <Fragment key={index}>
              {index > 0 ? " " : null}
              <span
                className={index < KEY_WORDS ? "quote-word quote-poster-key" : "quote-word"}
                style={{ animationDelay: `${index * 55}ms` }}
              >
                {word}
              </span>
            </Fragment>
          ))}
        </p>
        {quote?.author ? (
          <footer className="relative mt-1.5 text-xs font-semibold" style={{ color: "var(--muted)" }}>
            {quote.author}
          </footer>
        ) : null}
        <span aria-hidden="true" className="quote-poster-sweep mt-1.5" />
      </blockquote>
    </section>
  );
}

/** How many of the quote's first words are painted in Spark. */
const KEY_WORDS = 2;

/** The quote's words, for the one-by-one reveal. */
export function quoteWords(text: string): string[] {
  return text.split(/\s+/).filter(Boolean);
}

const REVEAL_KEY = "palee.quote-revealed-on";

/** True the first time a quote shows on a given day on this device; remembers it. */
export function firstQuoteToday(store: Pick<Storage, "getItem" | "setItem"> | null, today: string): boolean {
  if (!store) return false;
  try {
    if (store.getItem(REVEAL_KEY) === today) return false;
    store.setItem(REVEAL_KEY, today);
    return true;
  } catch {
    return false;
  }
}

/**
 * One sentence per line: the pieces are glued without a space after the full
 * stop, so break after . ! ? … when a new capital letter follows. Written
 * without a lookbehind, which older iPhones (WebKit before 16.4) cannot even
 * parse: there the whole page's script fails and the app never opens.
 */
export function greetingSentences(text: string): string[] {
  return (text.match(/[\s\S]+?(?:[.!?…]+(?=\s*\p{Lu})|$)/gu) ?? [])
    .map((sentence) => sentence.trim())
    .filter(Boolean);
}
