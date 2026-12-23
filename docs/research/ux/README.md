# UI and UX research

What should a calm, professional, voice first language app look like, how much text should it put on screen, and how should progress and game elements feel? We read the research on visual first impressions, reading on screens, icons and labels, gamification and motivation, streaks, language anxiety, conversational timing and speech rate, then turned it into rules for Intuye.

Checked 22 December 2026. Read it again before a redesign, and test the rules with learners (see the end).

## What we asked

| Question | Why it matters for Intuye |
|---|---|
| Does a sober, simple look help or just look plain? | The December redesign borrowed Duolingo's chunky, colourful style, and it read as busy |
| How much text do people actually read? | Screens had hint lines, captions and explanations on top of the content |
| Can icons replace words? | Cutting text tempts you to go icon only |
| Do points, levels and celebrations help people learn? | Skills, XP and perks shipped in PR #20 with toasts, a full screen level up and confetti |
| What does a conversation need from a voice first app? | Say and rehearsals now start from a mic and speak replies |

## Findings

### First impressions come from complexity and colour

People decide whether they like an interface within a split second, and that first impression goes on to shape what they think of its usability and how far they trust it. Colourfulness and visual complexity are the two things they notice first. Reinecke and colleagues measured this on 450 websites rated by 548 people (CHI, April 2013).

Looks also change how usable something seems. Kurosu and Kashimura found that how easy an interface looked depended more on how beautiful it was than on how usable it really was, with a correlation of 0.59 between beauty and apparent ease of use (CHI, May 1995). Tractinsky replicated it in a different culture and found the link even stronger (CHI, March 1997).

So the look is part of the product. A busy, loud screen makes a capable app feel harder to use before anyone taps it.

### Colour carries personality, and saturation turns it up

Hue maps onto brand personality, with blue reading as competent, and saturation and lightness amplify whatever a hue says (Labrecque and Milne, Journal of the Academy of Marketing Science, September 2012). A screen full of saturated colours says excitement. A neutral page with one blue accent says competence, which is what a professional learner wants from a tool they'll talk to every day.

### People read very little

In a naturalistic study of 25 people's everyday browsing, Weinreich and colleagues logged every page view (ACM Transactions on the Web, February 2008). Nielsen's analysis of that data found people have time to read at most 28% of the words on an average page, and 20% is more likely. Each extra 100 words buys only about 4.4 more seconds of attention (May 2008).

For learning in particular, extra words get in the way. Mayer and Moreno's coherence principle, from twelve years of experiments, is that people learn better when extraneous words, pictures and sounds are left out (Educational Psychologist, January 2003). Hint lines, captions that repeat a button's label and decorative explanations all count as extraneous.

### Icons need short labels

Wiedenbeck compared buttons with labels only, icons only and both (Behaviour and Information Technology, 1999). In the first session people did best with labels, alone or with icons. A week later, those who had learned with icons only remembered the least. Icons with a one or two word label are the safe choice. Icon only works for a handful of actions everyone knows, like play, close and star, and still needs an accessibility label.

### Points and levels help a little, and can backfire

* A meta-analysis of gamified learning found small positive effects on what people learn, on motivation and on behaviour. The effect on learning held up in the most rigorous studies, and the effect on motivation didn't hold up as well (Sailer and Homner, Educational Psychology Review, published online August 2019).
* In a 16 week course, students who got a leaderboard and badges became less motivated, less satisfied and less empowered over time than students in the same course without them, and the drop in motivation lowered their exam scores (Hanus and Fox, Computers and Education, January 2015).
* Points, levels and leaderboards made people do more of a task, but didn't change how much they enjoyed it or how competent they felt. They worked as extrinsic incentives (Mekler and colleagues, Computers in Human Behavior, June 2017).
* Across 128 experiments, expected rewards given for taking part, finishing or performing undermined people's own interest in an activity (Deci, Koestner and Ryan, Psychological Bulletin, November 1999).
* What makes games compelling is a sense of choice, a sense of getting better and connection with others, plus controls that feel intuitive (Ryan, Rigby and Przybylski, Motivation and Emotion, December 2006).

So the parts of a game worth keeping are the ones that give information and choice. A level that tells you how far your speaking has come is feedback. Confetti and a reward after every sentence are incentives, and incentives are what wear motivation down.

### Streaks hurt when they break

People keep going while a logged streak is intact, but once it breaks they do less, and in a language app some switched to a new language instead of starting the same one again (Silverman and Barasch, Journal of Consumer Research, April 2023). Intuye has no streaks, and this is why it should stay that way.

### Speaking is where learners feel exposed

Foreign language anxiety is its own kind of anxiety, built from fear of negative evaluation and communication apprehension, and it bites hardest when learners have to speak (Horwitz, Horwitz and Cope, The Modern Language Journal, Summer 1986). A calm interface with no red crosses, no failure sounds and no audience fits that. So does private practice with optional extra challenge.

### Conversation runs on fractions of a second

Across ten languages, people avoid talking over each other and keep the silence between turns short. Average gaps differ between languages by no more than about a quarter of a second (Stivers and colleagues, PNAS, June 2009). In English the average gap is about 239 milliseconds (as summarised by Jacoby and colleagues, arXiv, April 2024). Answering too early cuts the speaker off, and answering too late makes the exchange feel unnatural, so end of turn detection is a balance (TurnMaster benchmark, arXiv, December 2026).

Learners hesitate far longer than native speakers, so Intuye can't copy human timing on the listening side. It can on the speaking side, by starting to speak the first sentence of a reply as soon as it exists and stopping the moment the learner cuts in.

### Slower speech helps beginners, natural speech trains the ear

Slowing speech helped comprehension mostly for beginners (Griffiths, TESOL Quarterly, 1992). Practising at a natural rate led to bigger gains over time than practising at a slow one (Hayati, Creative Education, 2010). The fix is a speed control that's always one tap away, with beginners starting slower and everyone free to move up.

## Rules for Intuye

| Rule | From |
|---|---|
| **Neutral pages, one blue accent.** Skill colours appear only as small dots, rings and bars that label what something belongs to. No gradients, glows or confetti | First impressions, colour |
| **Standard system type.** SF Pro on iPhone, the system UI font on the web, and New York or Newsreader for the language being learned | Colour and complexity, a professional tone |
| **Flat, quiet surfaces.** Cards with a hairline, buttons without a raised edge, no drop shadows | Visual complexity |
| **A word budget.** A screen's own words (not the learner's content) stay under about 15. No hint lines under controls, no captions that repeat a label, explanations behind an info button | Reading, coherence |
| **Icon plus a short label** for every main action. Icon only just for play, star, close and back, each with an accessibility label | Icons and labels |
| **Progress as information.** Levels, skills and the skill tree live on Progress. Elsewhere you see a small one line note when XP is earned. No full screen level up, no sounds, no badges on every screen | Gamification |
| **Choice over rewards.** Perks are practice modes you choose and can switch off | Gamification, motivation |
| **No streaks, leaderboards or hearts** | Streaks, gamification |
| **Speak first, stop instantly.** Replies stream and the first sentence is spoken while the rest arrives. Tapping the mic while it speaks stops it and listens | Conversation timing |
| **Speed one tap away.** Beginners start at 0.75×, everyone can switch between 0.75×, 1× and 1.25× | Speech rate |
| **Calm feedback.** Scores as plain percentages and words like "Close", never red crosses or failure sounds | Language anxiety |

## What changed because of this

| Before | After |
|---|---|
| Chunky buttons with a raised edge, cards on a ledge | Flat buttons and cards with a hairline |
| Rounded UI font (Nunito, SF Rounded) | System UI font |
| XP badge on Today, Say and the skill tree | XP shown only on Progress |
| Full screen level up with confetti | A small one line note when XP is earned or a level goes up |
| Night and dawn sky behind the skill tree, glowing and pulsing nodes | A plain tree on a card, filled nodes for what's unlocked, outlines for the rest |
| Hint lines under the mic ("Tap to talk, or hold while you talk") | The mic's state shows in the button itself, with the hint in its accessibility label |
| Long side panel of instructions in the web test build | A few lines and links |
| Perk descriptions of a sentence or two on every row | Perk name and level on the row, the description in its sheet |
| Every learner starts at 1× | Learners who pick "Just starting" begin at 0.75× |

## Limits

* Most of this research is on websites, courses and lab tasks, not language apps. The direction is consistent, but the effect sizes won't transfer exactly.
* Aesthetic preferences differ between cultures and people. Our learners may like more or less colour than these samples.
* Gamification research mixes many designs. Our skills and perks are gentler than a leaderboard, so the harms found for badges and leaderboards may be smaller for us, or absent.
* We haven't watched anyone use the redesign yet.

## Next steps

1. Watch five learners use Say, a scene and Progress for ten minutes each. Note where they hesitate, what they read and whether they notice their level at all.
2. Count how often hands-free and the speed control are used in first party analytics, and whether beginners move up from 0.75×.
3. Compare return visits in the second week for learners with perks switched on and off, to see whether practice modes help or just add noise.

## Sources

* Reinecke, Yeh, Miratrix, Mardiko, Zhao, Liu and Gajos, [Predicting users' first impressions of website aesthetics with a quantification of perceived visual complexity and colorfulness](https://kgajos.seas.harvard.edu/papers/reinecke13aesthetics.pdf), CHI, April 2013
* Kurosu and Kashimura, [Apparent usability vs. inherent usability](https://chi1995.chistatic.hosting.acm.org/proceedings/shortppr/mk_bdy.htm), CHI, May 1995
* Tractinsky, [Aesthetics and apparent usability: empirically assessing cultural and methodological issues](https://chi1997.acm.org/proceedings/paper/nt.html), CHI, March 1997
* Labrecque and Milne, [Exciting red and competent blue: the importance of color in marketing](https://link.springer.com/doi/10.1007/s11747-010-0245-y), Journal of the Academy of Marketing Science, September 2012
* Weinreich, Obendorf, Herder and Mayer, Not quite the average: an empirical study of Web use, ACM Transactions on the Web, February 2008, analysed in Nielsen, [How little do users read?](https://www.nngroup.com/articles/how-little-do-users-read/), May 2008
* Mayer and Moreno, [Nine ways to reduce cognitive load in multimedia learning](https://www.tandfonline.com/doi/abs/10.1207/S15326985EP3801_6), Educational Psychologist, January 2003
* Wiedenbeck, The use of icons and labels in an end user application program: an empirical study of learning and retention, Behaviour and Information Technology, 18(2), 1999
* Sailer and Homner, [The gamification of learning: a meta-analysis](https://link.springer.com/article/10.1007/s10648-019-09498-w), Educational Psychology Review, published online August 2019
* Hanus and Fox, [Assessing the effects of gamification in the classroom](https://doi.org/10.1016/j.compedu.2014.08.019), Computers and Education, January 2015
* Mekler, Brühlmann, Tuch and Opwis, [Towards understanding the effects of individual gamification elements on intrinsic motivation and performance](https://doi.org/10.1016/j.chb.2015.08.048), Computers in Human Behavior, June 2017
* Deci, Koestner and Ryan, [A meta-analytic review of experiments examining the effects of extrinsic rewards on intrinsic motivation](https://pubmed.ncbi.nlm.nih.gov/10589297/), Psychological Bulletin, November 1999
* Ryan, Rigby and Przybylski, [The motivational pull of video games: a self-determination theory approach](https://doi.org/10.1007/s11031-006-9051-8), Motivation and Emotion, December 2006
* Silverman and Barasch, [On or off track: how (broken) streaks affect consumer decisions](https://academic.oup.com/jcr/article-abstract/49/6/1095/6623414), Journal of Consumer Research, April 2023
* Horwitz, Horwitz and Cope, [Foreign language classroom anxiety](https://www.ling.ohio-state.edu/research/groups/lacqueys/readings/horowitz.pdf), The Modern Language Journal, Summer 1986
* Stivers and colleagues, [Universals and cultural variation in turn-taking in conversation](https://pubmed.ncbi.nlm.nih.gov/19553212/), PNAS, June 2009
* Jacoby, Zhang, Mohan and Coady, [Human latency conversational turns for spoken avatar systems](https://arxiv.org/abs/2404.16053), arXiv, April 2024
* [TurnMaster: a synthetic spoken dialogue benchmark for voicebot end of turn detection](https://arxiv.org/abs/2612.05554), arXiv, December 2026
* Griffiths, Speech rate and listening comprehension: further evidence of the relationship, TESOL Quarterly, 1992
* Hayati, [The effect of speech rate on listening comprehension of EFL learners](https://www.scirp.org/journal/paperinformation.aspx?paperid=3014), Creative Education, 2010
