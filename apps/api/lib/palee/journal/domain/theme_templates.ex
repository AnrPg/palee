defmodule Palee.Journal.Domain.ThemeTemplates do
  @moduledoc """
  ADR-1000: ready weekly themes the Palee team picks from (ANR 2026-12-03:
  «templates and concrete ones»). Each has a title and a prompt in Greek
  and English, plus an optional athlete-of-the-week story pattern with a
  `{name}` and a `{feat}` to fill in. Picking one fills the platform form;
  nothing is published until the team saves a week.
  """

  @templates [
    {"progress", "Πριν και μετά", "Before and after",
     "Πού ήσουν πριν ένα χρόνο και πού είσαι τώρα;",
     "Where were you a year ago, and where are you now?"},
    {"progress", "Ένα μικρό PR", "A small PR",
     "Δεν χρειάζεται να είναι ρεκόρ ζωής. Τι έκανες καλύτερα αυτή την εβδομάδα;",
     "It doesn't have to be a lifetime best. What did you do better this week?"},
    {"progress", "Το πρώτο σου", "Your first",
     "Πρώτο pull-up, πρώτο double under, πρώτο muscle-up. Πες μας την ιστορία.",
     "First pull-up, first double under, first muscle-up. Tell us the story."},
    {"wod", "Το πιο δύσκολο WOD σου", "Your hardest WOD",
     "Ποιο ήταν και τι σε βοήθησε να το τελειώσεις;",
     "Which one was it, and what got you through it?"},
    {"wod", "Το αγαπημένο σου WOD", "Your favourite WOD",
     "Ποιο WOD θα έκανες ξανά και ξανά, και γιατί;",
     "Which WOD would you do again and again, and why?"},
    {"wod", "Η κίνηση που μισείς", "The move you hate",
     "Burpees, wall balls, thrusters; Ποια κίνηση αποφεύγεις και πώς τη δουλεύεις;",
     "Burpees, wall balls, thrusters? Which move do you avoid, and how are you working on it?"},
    {"community", "Ο partner σου", "Your partner",
     "Ποιος σε σπρώχνει να συνεχίσεις; Κάνε του tag και πες του ευχαριστώ.",
     "Who keeps you going? Tag them and say thanks."},
    {"community", "Ο coach που σε άλλαξε", "The coach who changed you",
     "Μια συμβουλή που δεν ξέχασες ποτέ. Ποια ήταν και ποιος σου την είπε;",
     "One piece of advice you never forgot. What was it, and who told you?"},
    {"community", "Το box σου σε μία φωτογραφία", "Your box in one photo",
     "Ανέβασε μια φωτογραφία που λέει τι σημαίνει για σένα το box σου.",
     "Share one photo that says what your box means to you."},
    {"recovery", "Η ανάκαμψη", "Recovery",
     "Ύπνος, φαγητό, stretching. Τι σε κρατά φρέσκο για την επόμενη προπόνηση;",
     "Sleep, food, stretching. What keeps you fresh for the next session?"},
    {"recovery", "Η μέρα ξεκούρασης", "Rest day",
     "Τι κάνεις τις μέρες χωρίς προπόνηση; Περπάτημα, mobility ή καναπές;",
     "What do you do on rest days? A walk, mobility or the sofa?"},
    {"mindset", "Ο επόμενος στόχος", "Your next goal",
     "Γράψε τον στόχο σου εδώ. Σε έναν μήνα θα δούμε μαζί πού έφτασες.",
     "Write your goal here. In a month we'll look at how far you got."},
    {"mindset", "Η μέρα που ήθελες να τα παρατήσεις", "The day you wanted to quit",
     "Τι σε έκανε να μείνεις; Ίσως βοηθήσει κάποιον που είναι εκεί τώρα.",
     "What made you stay? It might help someone who is there right now."},
    {"mindset", "Γιατί ξεκίνησες", "Why you started",
     "Θυμάσαι τον λόγο που μπήκες πρώτη φορά σε box; Ισχύει ακόμα;",
     "Remember why you first walked into a box? Is it still true?"},
    {"season", "Καλοκαίρι στο box", "Summer at the box",
     "Ζέστη, ιδρώτας και WOD έξω. Πώς προπονείσαι το καλοκαίρι;",
     "Heat, sweat and WODs outside. How do you train in summer?"},
    {"season", "Ο απολογισμός της χρονιάς", "Your year in review",
     "Τρία πράγματα που πέτυχες φέτος και ένα που θες για την επόμενη χρονιά.",
     "Three things you achieved this year, and one you want next year."}
  ]

  @athlete_stories [
    {"Από 0 σε {feat}, με σημειώσεις στο Journal κάθε εβδομάδα.",
     "From 0 to {feat}, with notes in the Journal every week."},
    {"Δεν χάνει προπόνηση: {feat} και πάντα με χαμόγελο.",
     "Never misses a session: {feat}, always with a smile."},
    {"Ο πρώτος που λέει γεια σε κάθε νέο μέλος. Αυτή την εβδομάδα: {feat}.",
     "The first to say hi to every new member. This week: {feat}."}
  ]

  def list do
    for {{group, title_el, title_en, prompt_el, prompt_en}, index} <- Enum.with_index(@templates) do
      %{
        id: "t#{index + 1}",
        group: group,
        title: %{"el" => title_el, "en" => title_en},
        prompt: %{"el" => prompt_el, "en" => prompt_en}
      }
    end
  end

  def athlete_stories do
    for {{el, en}, index} <- Enum.with_index(@athlete_stories),
        do: %{id: "s#{index + 1}", story: %{"el" => el, "en" => en}}
  end
end
