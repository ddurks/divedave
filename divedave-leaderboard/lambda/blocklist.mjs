import {
  DataSet,
  RegExpMatcher,
  englishDataset,
  englishRecommendedTransformers,
  pattern,
} from "obscenity";

const BLOCKED_WORDS = [
  "fuck",
  "shit",
  "bitch",
  "cunt",
  "asshole",
  "dick",
  "cock",
  "pussy",
  "nigger",
  "nigga",
  "faggot",
  "retard",
  "whore",
  "slut",
  "rape",
  "hitler",
  "nazi",
  "jizz",
  "wetback",
  "niglet",
  "kkk",
];

// Real words and surnames that contain a blocked word. The "rape" ones count
// only at the start of a word, or "GANGRAPE" would pass as "grape".
const INNOCENT_WORDS =
  /\b(?:g|d|c|sc|skysc)rape|\btrapeze|hancock|peacock|hitchcock|babcock|woodcock|cocktail|cockpit|cockatoo|cockroach|cockney|matsushita|yoshito|shital|shitake|nazir|\b(?:push|wish|cash|smash|crush|splash) it\b|dickson|dickens|dickinson|dickerson|scunthorpe/g;

const LIBRARY_INNOCENT_WORDS = [
  "dickson",
  "dickinson",
  "dickerson",
  "cockpit",
  "annal",
  "analise",
  "ranald",
  "cummings",
  "cummins",
  "fagan",
  "vandyke",
  "booboo",
  "shital",
];

const WHOLE_WORD_SLURS = [
  pattern`|spic|`,
  pattern`|spics|`,
  pattern`|paki|`,
  pattern`|pakis|`,
  pattern`|coon|`,
  pattern`|coons|`,
  pattern`|gook|`,
  pattern`|gooks|`,
  pattern`|pedo|`,
  pattern`|pedos|`,
];

const libraryMatcher = new RegExpMatcher({
  ...new DataSet()
    .addAll(englishDataset)
    .addPhrase((phrase) => {
      WHOLE_WORD_SLURS.forEach((slur) => phrase.addPattern(slur));
      LIBRARY_INNOCENT_WORDS.forEach((word) => phrase.addWhitelistedTerm(word));
      return phrase;
    })
    .build(),
  ...englishRecommendedTransformers,
});

const DIGIT_LETTERS = { 0: "o", 3: "e", 4: "a", 5: "s", 6: "g", 7: "t", 8: "b", 9: "g" };

// The library knows far more words; the spelling check catches the dotted,
// spaced and digit-swapped versions that it misses.
export function isBlockedName(name) {
  return libraryMatcher.hasMatch(name) || hasDisguisedWord(name);
}

function hasDisguisedWord(name) {
  const lower = name.toLowerCase();
  const decoded = lower.replace(/[03-9]/g, (digit) => DIGIT_LETTERS[digit] ?? "");
  const spellings = [lower, decoded.replaceAll("1", "i"), decoded.replaceAll("1", "l")];
  return spellings.some((spelling) => {
    const letters = spelling.replace(INNOCENT_WORDS, "").replace(/[^a-z]/g, "");
    return BLOCKED_WORDS.some((word) => letters.includes(word));
  });
}
