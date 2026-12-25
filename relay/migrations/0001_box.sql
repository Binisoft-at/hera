-- One sealed parcel per box, nothing else: no names, no accounts, no addresses, no time of the first use.
CREATE TABLE box (
    id    BLOB PRIMARY KEY,   -- 16 bytes both phones worked out from their shared key
    lock  BLOB NOT NULL,      -- SHA-256 of the token that opens it
    body  BLOB NOT NULL,      -- the parcel; only the two phones have the key
    tag   TEXT NOT NULL,      -- changes with every parcel
    until INTEGER NOT NULL,   -- deleted after this second
    once  INTEGER NOT NULL    -- 1: holds the first answer to an invitation, which only a closing may replace
);
