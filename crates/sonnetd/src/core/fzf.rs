// Scoring ported from fzf v0.75.0, src/algo/algo.go.
// Copyright (c) 2013-2026 Junegunn Choi. See docs/licenses/fzf-MIT.txt.

const MATCH: i32 = 16;
const GAP_START: i32 = -3;
const GAP_EXTEND: i32 = -1;
const BOUNDARY: i32 = 8;
const CONSECUTIVE: i32 = 4;
const FIRST_CHAR_MULTIPLIER: i32 = 2;
const V2_CELL_LIMIT: usize = 100 * 1024;

/// FZF's score-only matcher with scratch space reused across catalog fields.
#[derive(Default)]
pub(super) struct FzfMatcher {
    text: Vec<Letter>,
    starts: Vec<usize>,
    previous: Vec<Cell>,
    current: Vec<Cell>,
}

struct Letter {
    folded: char,
    bonus: i32,
}

#[derive(Clone, Copy, Default)]
struct Cell {
    score: i32,
    run: usize,
}

impl FzfMatcher {
    pub(super) fn score(&mut self, text: &str, pattern: &[char]) -> Option<i32> {
        let Some(&first) = pattern.first() else {
            return Some(0);
        };
        if pattern.len() > text.len() {
            return None;
        }

        self.text.clear();
        self.starts.clear();
        let mut previous = Class::White;
        for (index, letter) in text.chars().enumerate() {
            let folded = fold(letter);
            let class = Class::of(letter);
            self.text.push(Letter {
                folded,
                bonus: class.bonus_after(previous),
            });
            previous = class;
            if pattern.get(self.starts.len()) == Some(&folded) {
                self.starts.push(index);
            }
        }
        if self.starts.len() != pattern.len() {
            return None;
        }
        if pattern.len() == 1 {
            let mut best = 0;
            for letter in self.text.iter().filter(|letter| letter.folded == first) {
                best = best.max(MATCH + letter.bonus * FIRST_CHAR_MULTIPLIER);
                if letter.bonus >= BOUNDARY {
                    break;
                }
            }
            return Some(best);
        }

        // Match fzf's bounded-work fallback for unusually long inputs.
        if self.text.len() * pattern.len() > V2_CELL_LIMIT {
            return Some(self.score_v1(pattern));
        }
        Some(self.score_v2(pattern, first))
    }

    fn score_v2(&mut self, pattern: &[char], first: char) -> i32 {
        let end = self
            .text
            .iter()
            .rposition(|letter| Some(&letter.folded) == pattern.last())
            .map_or(0, |index| index + 1);
        self.previous.resize(end, Cell::default());
        self.current.resize(end, Cell::default());
        let mut left = 0;
        let mut in_gap = false;
        for (index, letter) in self.text[..end].iter().enumerate().skip(self.starts[0]) {
            let cell = if letter.folded == first {
                in_gap = false;
                Cell {
                    score: MATCH + letter.bonus * FIRST_CHAR_MULTIPLIER,
                    run: 1,
                }
            } else {
                let score = (left + gap_penalty(in_gap)).max(0);
                in_gap = true;
                Cell { score, run: 0 }
            };
            self.previous[index] = cell;
            left = cell.score;
        }

        // Each row consumes one query character. A diagonal scores a match,
        // a horizontal move scores a gap, and query characters cannot be skipped.
        let mut best = 0;
        for (&target, &start) in pattern.iter().zip(&self.starts).skip(1) {
            best = 0;
            left = 0;
            in_gap = false;
            for index in start..end {
                let gap = left + gap_penalty(in_gap);
                let raw_bonus = self.text[index].bonus;
                let (matched, run) = if self.text[index].folded == target {
                    let diagonal = self.previous[index - 1];
                    let base = diagonal.score + MATCH;
                    let (bonus, run) = self.run_bonus(index, diagonal.run);
                    if base + bonus < gap {
                        (base + raw_bonus, 0)
                    } else {
                        (base + bonus, run)
                    }
                } else {
                    (0, 0)
                };
                in_gap = matched < gap;
                left = matched.max(gap).max(0);
                self.current[index] = Cell { score: left, run };
                best = best.max(left);
            }
            std::mem::swap(&mut self.previous, &mut self.current);
        }
        best
    }

    fn score_v1(&self, pattern: &[char]) -> i32 {
        let end = self.starts[pattern.len() - 1] + 1;
        // Tighten the first matching span by scanning backwards from its end.
        let mut remaining = pattern.len();
        let mut start = self.starts[0];
        for index in (start..end).rev() {
            if self.text[index].folded == pattern[remaining - 1] {
                remaining -= 1;
                if remaining == 0 {
                    start = index;
                    break;
                }
            }
        }
        let (mut score, mut matched, mut run, mut in_gap) = (0, 0, 0, false);
        for index in start..end {
            if self.text[index].folded == pattern[matched] {
                let (bonus, next_run) = self.run_bonus(index, run);
                score += MATCH
                    + if matched == 0 {
                        bonus * FIRST_CHAR_MULTIPLIER
                    } else {
                        bonus
                    };
                run = next_run;
                in_gap = false;
                matched += 1;
            } else {
                score += gap_penalty(in_gap);
                run = 0;
                in_gap = true;
            }
        }
        score
    }

    fn run_bonus(&self, index: usize, previous_run: usize) -> (i32, usize) {
        let bonus = self.text[index].bonus;
        if previous_run == 0 {
            return (bonus, 1);
        }
        let first_bonus = self.text[index - previous_run].bonus;
        if bonus >= BOUNDARY && bonus > first_bonus {
            (bonus, 1)
        } else {
            (bonus.max(first_bonus).max(CONSECUTIVE), previous_run + 1)
        }
    }
}

pub(super) fn fold(letter: char) -> char {
    letter.to_lowercase().next().unwrap_or(letter)
}

fn gap_penalty(in_gap: bool) -> i32 {
    if in_gap { GAP_EXTEND } else { GAP_START }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Class {
    White,
    Delimiter,
    Punctuation,
    Lower,
    Upper,
    Letter,
    Number,
}

impl Class {
    fn of(letter: char) -> Self {
        match letter {
            '/' | ',' | ':' | ';' | '|' => Self::Delimiter,
            c if c.is_lowercase() => Self::Lower,
            c if c.is_uppercase() => Self::Upper,
            c if c.is_numeric() => Self::Number,
            c if c.is_alphabetic() => Self::Letter,
            c if c.is_whitespace() => Self::White,
            _ => Self::Punctuation,
        }
    }

    fn bonus_after(self, previous: Self) -> i32 {
        match (previous, self) {
            (_, Self::White) | (Self::White, _) => BOUNDARY + 2,
            (Self::Delimiter, _) => BOUNDARY + 1,
            (Self::Punctuation, _) => BOUNDARY,
            (Self::Lower, Self::Upper) => BOUNDARY + GAP_EXTEND,
            (previous, Self::Number) if previous != Self::Number => BOUNDARY + GAP_EXTEND,
            (_, Self::Punctuation | Self::Delimiter) => BOUNDARY,
            _ => 0,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scores_match_fzf_v2_boundary_gap_and_run_examples() {
        let mut matcher = FzfMatcher::default();
        for (text, query, expected) in [
            ("fooBarbaz1", "obz", Some(49)),
            ("foo bar baz", "fbb", Some(78)),
            ("foo/bar/baz", "fbb", Some(76)),
            ("fooBarBaz", "fbb", Some(74)),
            ("fooBar Baz", "foob", Some(114)),
            ("foobar fb", "fb", Some(62)),
            ("Firefox", "ff", Some(47)),
            ("Firefox", "ffx", Some(60)),
            ("Firefox", "xff", None),
            ("Éditeur", "éd", Some(62)),
        ] {
            let pattern: Vec<_> = query.chars().map(fold).collect();
            assert_eq!(matcher.score(text, &pattern), expected, "{text} / {query}");
        }
    }

    #[test]
    fn long_metadata_uses_the_greedy_first_match() {
        let mut matcher = FzfMatcher::default();
        let text = format!("foobar fb{}", " ".repeat(V2_CELL_LIMIT / 2));
        assert_eq!(matcher.score(&text, &['f', 'b']), Some(48));
    }
}
