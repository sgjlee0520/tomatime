"""Mac 1.2.6 store text + review notes (answers the 1.0 rejection, 4.3(a)). Usage: python3 tools/listing-mac.py [--push]"""
import sys

from asc import api

MAC_VERSION = "f68107d0-6302-403c-8fbc-0cae9eaf9769"
LOC = "6915366d-310e-4b7e-9322-fe21cc261405"      # en-US
REVIEW = "c81d815c-afc9-4aba-9272-2605a56bad23"

PROMO = ("Focus together. Start tomatoes at the same second as your study group, see who's focusing right now, "
         "and keep one timer on your Mac, iPhone and Apple Watch.")

KEYWORDS = "pomodoro,study group,friends,focus,timer,menubar,apple watch,productivity,deep work,habit"

DESC = """Tomatime is a tomato focus timer for studying and working with other people. It lives in your Mac's menu bar, and your iPhone and Apple Watch follow the same timer.

FOCUS TOGETHER: GROUPS
• Make a group for your study partner or your class (up to 6 people) and send the invite code. Join as many groups as you like.
• See every member live: focusing (which tomato, minutes left), on a break, or how many minutes they did today.
• Start a group tomato of any length: every member's Mac shows a 10-second countdown, and everyone who joins starts at the same second.
• Take the 10-minute group break together; the next group tomato starts with another countdown.
• Want a longer one? Anyone in a group tomato can change its length for everyone, or pick a different tomato for the next round.
• Nothing starts on your Mac unless you click Join, or turn on auto-join for that group.
• A friend on a tomato of their own? Join it from the group's menu, and yours ends when theirs does.
• The menu bar shows how many friends are focusing right now.

ONE TIMER ON MAC, IPHONE AND APPLE WATCH
Sign in with Apple and start, pause or stop on any device: the others follow. The countdown stays on your iPhone Lock Screen and in the Apple Watch Smart Stack.

EXAM MODE
Tomatoes and breaks back to back, alone or with your group: 25, 60, 45 and 45 minutes of focus with 8, 10 and 20 minute breaks in between, then a walk. Breaks start by themselves. Or type your own plan.

TOMATO CALENDAR
Every focused minute lands on a calendar, and your own Macs add up through iCloud. Each group has its own tab with everyone's minutes and this week's ranking. Click a day to see each person's time.

PICK A TOMATO
• Green 20 · Red 25 · Golden 45 · Diamond 60 minutes, or type your own length, up to 8 hours
• When time's up, a pulsing red screen covers every display. Pick a 5 or 10 minute break, a break that starts the next tomato by itself, or more minutes (press 1 to 9 for that many).
• Countdowns stressful? Pick the Cutesy Version in the menu: no big countdown numbers, and a pink waterfall with bouncy "time is up!" letters instead of the red screen.
• Start With a Break: a 5 or 10 minute break first, then your tomato starts by itself.
• Optional: the time's-up screen when a break ends too. It asks if you're ready, and your next tomato starts when you click Yes.

Also: live countdown in the menu bar, optional Open at Login, a steady break screen with Reduce Motion.

Groups and syncing use Sign in with Apple; you can delete your account in the app. Without signing in, Tomatime works offline and nothing leaves your Mac. No ads, no tracking."""

NOTES = """Regarding the 4.3(a) rejection of 1.0: this is version 1.2.6, and it is not a plain timer. Its main features are Groups (several people start a tomato at the same second, see each other's live status, take breaks together, and compare minutes in a weekly ranking) and one shared timer across Mac, iPhone and Apple Watch. The iPhone and Apple Watch app is this same app record (6832374095), approved on the App Store as 1.2. All code and artwork are our own (the source is public on GitHub at sgjlee0520/tomatime).

Tomatime is a menu-bar app with no Dock icon. After launch, click the tomato and countdown in the menu bar (top right).

Timer: pick a tomato (Green, 20 min, is the shortest) and click Start. At 0:00 a red screen covers all displays with break choices. "Cutesy Version" in the menu swaps the red screen for a pink waterfall and hides the big break countdown; "Custom tomato..." with 1 minute is the quickest way to see it. "Start With a Break" (under Start) runs a 5 or 10 minute break, then the tomato. New in 1.2.6: with "Time's Up Screen After Breaks Too" on, a "Break's over!" screen asks "Are you ready?" when a break ends, and the next tomato starts when you click Yes.

Groups (Groups submenu):
1. Groups > New Group... > Sign in with Apple, type a display name and a group name. You get an invite code; a second Apple ID can enter it under Groups > Join with Code... (up to 6 people).
2. The group shows in the menu with each member's live status. "Start group tomato" > pick a tomato: a 10-second countdown shows on every member's Mac; people click Join and start together. After it, the group can take a 10-minute group break, then the next round starts with another countdown.
3. While a group tomato runs, its line in the group's menu can change its length for everyone in it. The red screen after it offers the group break, with the same tomato next or another one.
4. Exam mode (in the menu, and under "Start group tomato") runs a plan of tomatoes and breaks back to back; "Exam mode > Change the Plan..." edits it.
5. Tomato Calendar... shows each day's minutes; each group has a tab with everyone's minutes and this week's ranking.
6. New in 1.2.6: when a member runs a tomato of their own (not a group tomato), the group's menu shows "Join <name> (N min left)"; your tomato then ends at the same second as theirs.

Sync: sign in with the same Apple ID in Tomatime on iPhone; start, pause or stop on one device and the others follow.

Account deletion: Groups > Delete My Groups Account... deletes the account and its data and revokes Sign in with Apple, all in the app. Groups are free; there are no in-app purchases in this version.

Our server is Google Firebase (Auth + Firestore). It stores the display name, groups, timer status and minutes."""

WHATS_NEW = """• Join a friend's tomato: when someone in your group is on a tomato of their own, the group's menu shows Join with their name. Your tomato then ends when theirs does.
• Time's Up Screen After Breaks Too now asks "Are you ready?" when a break ends, in Exam mode too. Your next tomato starts when you click Yes.
• Your Mac stays awake while a tomato or break runs, so the time's-up screen comes on time and turns a dark display back on."""
for name, text, limit in (("whatsNew", WHATS_NEW, 4000), ("promo", PROMO, 170), ("keywords", KEYWORDS, 100), ("description", DESC, 4000), ("notes", NOTES, 4000)):
    print(f"{name}: {len(text)}/{limit}")
    assert len(text) <= limit, name

if "--push" in sys.argv:
    api("PATCH", f"/v1/appStoreVersions/{MAC_VERSION}", {"data": {"type": "appStoreVersions", "id": MAC_VERSION,
        "attributes": {"versionString": "1.2.6"}}})
    api("PATCH", f"/v1/appStoreVersionLocalizations/{LOC}", {"data": {"type": "appStoreVersionLocalizations", "id": LOC,
        "attributes": {"description": DESC, "keywords": KEYWORDS, "promotionalText": PROMO, "whatsNew": WHATS_NEW}}})
    api("PATCH", f"/v1/appStoreReviewDetails/{REVIEW}", {"data": {"type": "appStoreReviewDetails", "id": REVIEW,
        "attributes": {"notes": NOTES}}})
    print("pushed")
