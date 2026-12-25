# Hera's relay

A letterbox for sealed parcels between two people who share numbers in Hera. One file (`src/index.js`), one table, no packages in the running code.
It can't open a parcel, knows no names and keeps no log. `src/index.js` says what each address does.

**Putting it online:** GitHub, Actions, "Relay". Without the tick it only runs the tests. With it, `setup.mjs` makes the address and the database
in the EU (once), and `check.mjs` sends a real parcel there and back. Tests on your own machine: `npm ci && npm test`.

## What it keeps

One row per box: the newest parcel, the hash of the word that opens it, and when it runs out. A parcel nobody renews can't be fetched any more after
22 days, the daily job deletes it, and for 7 more days Cloudflare could bring the row back (free plan). Together that is 30 days at most.

A parcel can be a minute on its way, and one person may use two devices. So a device looks first and says with its parcel what it saw
(`Hera-After`). If something else lies there by now the relay turns the parcel down, and the device looks again.

## Invitations

Whoever has an invitation link can compute the box of the answer and its word. So the first answer stays: nobody can replace or delete it. Only a body
of at most 13 bytes may take its place, that is how the one who invited closes the box. Somebody else with the link can therefore still

- answer first,
- read the name in the answer,
- close the box before the answer was picked up, so the invitation has to be made again.

They can't put their own answer in the place of another one. The code that both phones show after the first contact settles any doubt.

## Limits, and what they don't stop

One caller gets 60 requests a minute, 20 of them for storing. One caller is one IPv4 address or one IPv6 /64, however many addresses somebody uses in it.
Cloudflare counts per location and only roughly. This keeps one caller below the 100,000 rows a day that may be written for free (86,400 at most).

It doesn't stop somebody with many addresses, for example a few rented servers, or an IPv6 /56 or /48, which is 256 or 65,536 callers.
The address of the relay is public, and a key inside the app wouldn't be a secret either. On the free plan that person can

- **use up the day's writing** from two callers on. Until midnight UTC nobody can store anything. Fetching goes on.
- **fill the database** (500 MB, about 7,500 of the largest parcels): one caller needs over six hours, twenty need twenty minutes. Then nobody can store
  anything new until rows run out after 22 days, or until the owner empties the table: at Cloudflare, D1, hera-relay, Console,
  `DELETE FROM box`. That also removes everybody's waiting parcels and answers.
- **use up the day's requests** (100,000), even from a single address, because refused requests and the page `/i` count too. Until midnight UTC
  the relay doesn't answer at all.

Nobody gets to read or change a parcel this way, and people can still send each other a file from Hera meanwhile. A paid plan lifts the daily
limits, but there Cloudflare can bring a row back for 30 days instead of 7, and the "30 days at most" that people agreed to would be untrue.
Firewall rules would need an own domain and a Hera that uses it, because `workers.dev` allows none.
