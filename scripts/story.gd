class_name Story
## Everything there is to read. One family's diary runs the length of the
## trail; the rest is chosen by place, so the same stone always says the same.

## Ruth Tolliver's diary, 1849. Each page waits at a fixed point on the road.
const PAGES := [
	{"station": 2600.0, "kind": "wreck", "title": "The first page",
		"text": "April 1849. Two miles out and already the road is lined with what people thought they could not live without. Amos has put his mother's bureau in the grass. I am leaving something too: a page, wherever we stop. Wren says it is like dropping breadcrumbs. If you are reading this, you are behind us, and we are well.\n\n— Ruth Tolliver"},
	{"station": 21400.0, "kind": "spring", "title": "Sweet water",
		"text": "Wren learned to fish today. She caught nothing and declared it the best day of her life. Button fell in twice and shook himself dry on the bread. He is no use as a guard dog. He greets everyone as if he had been waiting for them in particular.\n\nAmos walked beside the oxen till dark, singing. I had forgotten that he sang."},
	{"station": 58200.0, "kind": "grave", "title": "What the marker says",
		"text": "AMOS TOLLIVER\nMay 2, 1849\nHe sang to the oxen\n\nTucked under the stone, folded small:\n\nIt was the cholera, and it took one day. We could not stay. Button would not leave him. Wren called until she had no voice. I have asked every wagon behind us to put down a little food as they pass. Whoever you are, be kind to our dog."},
	{"station": 148000.0, "kind": "skull", "title": "Written on bone",
		"text": "No paper dry today, so I am writing on a buffalo, as the others do. Wren drives now. She is nine. She stands on a box to see over the oxen, and they mind her better than they ever minded me.\n\nWe do not speak about Button. We both look back, though."},
	{"station": 331000.0, "kind": "camp", "title": "A page left with strangers",
		"text": "The people at this fire tell you a woman gave their cousins a page last summer and made them promise to pass it on.\n\nA family from Ohio has taken us into their company. They have six children and one frying pan. Wren laughed at supper. I went behind the wagon so she would not see me cry over it."},
	{"station": 618000.0, "kind": "wreck", "title": "What we carried",
		"text": "The rear axle went at noon. The Ohio people could not wait, and I would not have let them. We have made a cart of the front half.\n\nLeft here: the stove, the good chairs, eleven books. Kept: the seed box, Amos's coat, Wren's shoes, this diary. It is strange how light a life is when you must pull it."},
	{"station": 1003000.0, "kind": "overlook", "title": "Under the stones",
		"text": "You can see the great chimney from here. Wren wanted to build a tower so that it would have a friend, and this is it. It took all afternoon, and we had no afternoon to spare.\n\nI find I do not regret it. Put a stone on for us."},
	{"station": 1446000.0, "kind": "register_rock", "title": "Names in the rock",
		"text": "Cut deep, at the height a child could reach:\n\nWREN TOLLIVER 1849\nRUTH T.\nAMOS T.\nBUTTON\n\nAnd on a page wedged in the crack below: She did all four herself. She said it would not be true otherwise, that we all came this way."},
	{"station": 1849000.0, "kind": "trapper", "title": "The trapper's story",
		"text": "\"Tolliver? Tall woman, small girl, half a wagon. I took them in when the snow came early. She paid me in mending. The girl beat me at checkers all winter, and never once let me win.\"\n\nHe has kept the page flat in his Bible: We are not lost. We are only slow."},
	{"station": 2231000.0, "kind": "cabin", "title": "Winter quarters",
		"text": "Four months in this room. I know every log. Wren had the fever in January, and I made every bargain I could think of with anyone who might be listening.\n\nIn March she sat up and asked whether apple trees grow in Oregon. I said I had carried the seeds all this way on purpose. That was not true until I said it."},
	{"station": 2893000.0, "kind": "grave", "title": "Not a grave",
		"text": "It looks like a grave, but the marker reads:\n\nHERE LIES ONE CART\nIt did its best\n\nWe are walking from here. The mountains are so green that Wren does not believe in them. I have the seeds in my pocket. — R.T."},
	{"station": 3404000.0, "kind": "cabin", "title": "The last page",
		"text": "One more ridge, they say. This is my last sheet, so I will say it plainly. If you have followed these pages, you have kept us company, and I thank you.\n\nWe mean to stop in Oregon City, on the hill above the falls. Look for an apple tree. It will be a very small one. Come in without knocking."},
]

const EPITAPHS := [
	"SARAH PELL, aged 24\nand her son, one day\nAsleep on the prairie",
	"J. HOLLIS\nDrowned at the crossing\nHis hat was found",
	"OUR LITTLE ANNIE\n1846 – 1849\nStep softly",
	"UNKNOWN MAN\nFound here. Buried by strangers\nwho wished they had known him",
	"M. ABERNATHY\nCholera, June 9\nWell at breakfast",
	"TOM REDD, teamster\nHe never lost an ox",
	"FATHER\nWe will tell them about you",
	"ELIZA WICKS, aged 61\nShe wanted to see the ocean\nCarry on for her",
	"TWO BROTHERS NAMED COLE\nThey had quarrelled\nThey had made it up",
	"P. LINDQVIST\nBorn in Uppsala, died here\nIt was a long walk",
	"DOC FARRELL\nPhysician, of no use to himself",
	"HENRY, A GOOD OX\nDo not laugh",
]
const SKULLS := [
	"WATER GOOD 1 MILE. GRASS POOR AFTER. — Peoria Co.",
	"JOHN: GONE AHEAD WITH THE PIKE COUNTY TRAIN. BRING THE KETTLE. — M.",
	"DO NOT CAMP HERE. WOLVES.",
	"Boston Company passed June 11. All well but the cook.",
	"KEEP A FIRE AT NIGHT AND THEY WILL LET YOU BE.",
	"A crow has stolen my spectacles. Reward.",
	"MARY ELLEN SAID YES.",
	"YARROW FOR FEVER. THREE GOOD HANDFULS MAKE A DOSE.",
	"If you are my brother, I am sorry. If not, good day to you.",
	"SOFT STEP, DOWN WIND, AND THE ANTELOPE WILL WAIT FOR YOU.",
	"TRADE YOUR HIDES WEST OF HERE. BETTER PRICE.",
	"214 miles since anyone sang.",
]
const NOTES := [
	"Gone to check the lines. Beans in the pot. Do not trust the third step.",
	"To whoever finds this: the roof leaks over the table, so I moved the table. Then it leaked over the bed. I am going to California.",
	"Take what you need and leave the wood box full. That is the whole law here.",
	"November. Snow to the sill. I have named the mice.",
	"I built this with my own two hands and one good window. If you are warm in it, then I did well.",
	"Elk come down to the water at first light. I have stopped shooting them. I just like to know that they are there.",
]
const CAMPERS := [
	["\"Sit, sit. There's room at the fire, and we're tired of our own stories.\"", "They are from Indiana. They have been arguing about a map for three days."],
	["\"You're the first new faces in a week. Is it true they have ice in Independence?\"", "The youngest is asleep in a flour barrel, with the flour still in it."],
	["\"We buried nobody this month,\" the man says, as another might mention the weather.", "He knocks on the wagon box when he says it."],
	["\"My husband says we're lost. I say you can't be lost on a road.\"", "Her husband, behind her, shakes his head at you slowly."],
	["\"We had a piano,\" the woman says.", "Nobody at the fire adds anything to this for some time."],
	["\"Is that your wagon? It leans.\"", "It does not lean. You look at it twice anyway."],
	["\"We turned back once already. Then we turned back from turning back.\"", "They offer you coffee that has been boiled a good many times."],
	["\"Rest your feet. The road will still be there. That's what's wrong with it.\"", "A fiddle leans on the wheel, two strings short."],
]
const TRAPPER := [
	"\"Folks clomp about like cattle, then wonder where the deer went. Get low. Go slow. They hear your boots before they see your hat.\"",
	"\"A bear doesn't want you. A bear wants you to leave. Give him that, and you'll both have a nice day.\"",
	"\"Wolves won't cross firelight. Forty winters, and I never saw one do it.\"",
	"\"I came out here for the quiet. Then they built a road through it.\"",
	"\"Grouse will sit till you step on 'em. Then your heart stops and off they go.\"",
	"\"Three hides make a good coat. Two make an argument.\"",
]
## [speaker (index in the party), line]. Heard by the fire.
const TALK := [
	[1, "I keep counting the plates. Four. Every night I count them, and it's a comfort."],
	[2, "If the Earth is round, are we walking downhill?"],
	[3, "I've decided I shall have a yellow door. I don't mind what the house is like, behind it."],
	[1, "My mother never went more than nine miles from where she was born. I think about that."],
	[2, "Josiah's my name, but on the trail I might be Joe. What do you think? No? All right."],
	[3, "Do the oxen know where we're going, or do they just trust us?"],
	[1, "Listen to that. Nothing. I used to be afraid of it."],
	[2, "I saw a star fall. I wished for a pie. I should have thought for longer."],
	[3, "When I'm old I'll say I walked it. The whole way. Nobody need know about the wagon."],
	[1, "You were humming today. You haven't done that since Missouri."],
	[2, "How will we know when we're there? Is there a sign?"],
	[3, "I left my doll on purpose. She'd have hated the dust. She's keeping house in the grass."],
	[1, "Tomorrow I'll drive for a while, and you can walk and look at things."],
	[2, "That woman in the diary left things so people would know. We ought to leave something too."],
]
const SIGHTS := {
	"wreck": "a wagon with nobody by it", "grave": "a marker standing alone", "cabin": "a roof",
	"camp": "smoke from a cooking fire", "trapper": "a thread of smoke", "overlook": "a flag on a pile of stones",
	"spring": "water shining", "skull": "something white with writing on it",
	"register_rock": "a rock with names cut in it", "bee_tree": "bees going to and from a dead tree",
}


static func pick(list: Array, id: String) -> Variant:
	return list[absi(hash(id)) % list.size()]


## The last words of the game, for those who followed the diary.
static func epilogue(pages: int, dog: bool) -> String:
	if pages < 4:
		return ""
	var text := "\n\nOn the hill above the falls there is an apple tree, no taller than a child, with a ring of stones around it."
	if pages < PAGES.size() and not dog:
		return text + " A girl looks up from watering it, and waves."
	text += " A girl looks up from watering it."
	if dog:
		text += " Then Button is running, faster than you have ever seen him run, and she is on her knees with her arms out before he gets there."
	if pages == PAGES.size():
		text += " Her mother comes to the door. You hold out twelve pages, tied with string. \"Oh,\" she says. \"You picked them all up.\""
	return text
