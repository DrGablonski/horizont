export const calendars = [
	{ name: "Privat", color: "#ffa97c" },
	{ name: "Arbeit", color: "#87b8ff" },
	{ name: "Sport", color: "#76dcc1" },
];
export const periods = [
	{
		name: "Vergangenheit", date: "Gestern", subtitle: "Montag, 16. Juni",
		events: [
			["08:30", "Schwimmen", "Stadtbad", 2],
			["11:00", "Wochenplanung", "Studio", 1],
			["17:00", "Kaffee mit Toni", "Café Mitte", 0],
		],
	},
	{
		name: "Jetzt", date: "Heute", subtitle: "Dienstag, 17. Juni",
		events: [
			["08:00", "Laufrunde am See", "6 km", 2],
			["10:30", "Design-Review", "Studio", 1],
			["14:00", "Projektbesprechung", "Raum 2", 1],
			["18:30", "Abendessen mit Lea", "Trattoria", 0],
		],
	},
	{
		name: "Zukunft", date: "Freitag", subtitle: "20. Juni",
		events: [
			["09:30", "Präsentation", "Studio", 1],
			["13:00", "Mittagessen mit Alex", "Markthalle", 0],
			["17:30", "Bouldern", "Kletterhalle", 2],
		],
	},
];
