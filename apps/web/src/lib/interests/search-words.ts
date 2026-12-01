/**
 * Words people type for a discipline that none of its names contain
 * (ADR-950). Language-neutral: brand names, everyday words and transliterations.
 * Keys are discipline keys; a word may point to several.
 */
export const SEARCH_WORDS: Record<string, readonly string[]> = {
  crossfit: ["wod", "box"],
  functional_fitness: ["functional"],
  strength: ["βάρη", "weights", "gym", "γυμναστήριο", "όργανα", "lifting"],
  olympic_lifting: ["olympic", "snatch", "clean and jerk", "αρασέ", "ζετέ"],
  powerlifting: ["squat", "bench", "deadlift", "πάγκος"],
  hiit: ["tabata", "interval", "διαλειμματική"],
  indoor_cycling: ["spin", "spinning"],
  cycling: ["ποδήλατο", "bike", "road bike", "mtb"],
  running: ["jogging", "run", "marathon", "μαραθώνιος", "τρέχω"],
  rowing: ["row", "κουπί", "erg"],
  endurance: ["triathlon", "ironman", "duathlon"],
  dance_fitness: ["zumba", "aerobics", "αεροβική"],
  bjj_grappling: ["jiu jitsu", "jiujitsu", "brazilian", "no gi"],
  martial_arts: ["aikido", "capoeira", "καποέιρα", "αϊκίντο"],
  mma: ["ufc", "mixed martial arts", "cage"],
  pole_aerial: ["pole dancing", "aerial silks", "hoop"],
  latin_dance: ["salsa", "bachata", "reggaeton", "kizomba", "σάλσα", "μπατσάτα"],
  street_dance: ["hip hop", "hiphop", "heels", "breakdance"],
  mobility: ["ευλυγισία", "flexibility"],
  stretching: ["ευλυγισία", "flexibility"],
  swimming: ["πισίνα", "pool", "κολύμπι", "κολυμπάω"],
  climbing_bouldering: ["climbing", "boulder"],
  physio_rehab: ["physio", "φυσιο", "τραυματισμός", "injury"],
  pilates_reformer: ["reformer"],
  kung_fu: ["wushu", "wing chun"],
  self_defense: ["αυτοάμυνα"],
  kettlebell: ["kb", "girevoy"],
  calisthenics: ["street workout", "bodyweight"],
  boxing: ["box", "μποξ"],
  yoga: ["vinyasa", "hatha", "ashtanga", "yin"],
  hot_yoga: ["bikram"],
  tai_chi_qigong: ["taichi", "chi kung"],
};
