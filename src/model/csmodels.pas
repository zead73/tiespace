unit CsModels;

(* Data models parsed from API JSON, plus small formatting helpers.

   Records with managed fields (strings, dynamic arrays) are returned by value;
   FPC initialises their managed fields, so we never FillChar them. *)

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpjson;

type
  TAttachment = record
    Kind: string;   // 'audio', 'image', …  (the JSON 'type')
    Origin: string; // e.g. 'youtube'
    Src: string;    // media URL
    Artist: string;
    Title: string;
    Genre: string;
  end;
  TAttachmentArray = array of TAttachment;

  TEntry = record
    PostId: string;
    AuthorId: string;
    AuthorUsername: string;
    Title: string;
    Slug: string;
    Content: string;
    CreatedAt: string;
    EditedAt: string; // set once the entry has been edited, else ''
    Topics: array of string;
    Attachments: TAttachmentArray;
    RepliesCount: Integer;
    BookmarksCount: Integer;
    IsNSFW: Boolean;
    ContentWarning: string; // author's short warning (API 0.9.0); '' when none
    RepliesDisabled: Boolean; // API 0.9.3: set at post time, fixed after
    HasEvent: Boolean;        // API 0.9.5: the fields below are '' / 0 without one
    EventTitle: string;
    EventLocation: string;
    EventLink: string;
    EventStartAt: string;     // ISO 8601 UTC
    EventEndAt: string;       // optional
    EventUtcOffset: Integer;  // the author's offset in minutes, east positive
    IsPublic: Boolean;
    Deleted: Boolean;
  end;
  TEntryArray = array of TEntry;

  TReply = record
    ReplyId: string;
    PostId: string;
    ParentReplyId: string;
    AuthorId: string;
    AuthorUsername: string;
    Content: string;
    CreatedAt: string;
    EditedAt: string; // set once the reply has been edited, else ''
    Deleted: Boolean;
  end;
  TReplyArray = array of TReply;

  TNotification = record
    Id: string;
    NType: string;
    ActorUsername: string;
    TargetId: string;
    TargetType: string;
    CreatedAt: string;
    Read: Boolean;
    MetaPostSlug: string;
    MetaAuthorUsername: string;
    MetaReplyId: string;
    MetaEventTitle: string;
  end;
  TNotificationArray = array of TNotification;

  TRoom = record
    Id: string;
    Slug: string;
    Name: string;
    LastMessageAt: Int64;
    SortOrder: Integer;
    OnlineCount: Integer;
  end;
  TRoomArray = array of TRoom;

  TChatMessage = record
    Id: string;
    UserId: string;
    Username: string;
    Content: string;
    Timestamp: Int64;
    IsChatAdmin: Boolean;
    IsAction: Boolean;
    IsArt: Boolean;   // /art: Content is decoded ASCII art, render verbatim
    Deleted: Boolean;
    ImageUrl: string;
    GifUrl: string;
  end;
  TChatMessageArray = array of TChatMessage;

  TConversation = record
    ConversationId: string;
    OtherUsername: string;
    OtherUserId: string;
    OtherDeleted: Boolean; // the correspondent's account has been deleted
    LastMessage: string;
    LastMessageAt: Int64;
    UnreadCount: Integer;
  end;
  TConversationArray = array of TConversation;

  TGuild = record
    Id: string;
    Name: string;
    Slug: string;
    FounderId: string;
    FounderUsername: string;
    Icon: string;
    Bio: string;
    Link: string;
    LinkText: string;
    MemberCount: Integer;
    ApprenticeCount: Integer; // absent on pre-apprenticeship guilds -> 0
    CreatedAt: string;
    IsMember: Boolean; // only set by Get Guild; prefer Role for state decisions
    Role: string;      // 'founder' | 'member' | 'apprentice' | '' (none/list view)
  end;
  TGuildArray = array of TGuild;

  TGuildMember = record
    Username: string;
    DisplayName: string;
    Role: string;
    JoinedAt: string;
  end;
  TGuildMemberArray = array of TGuildMember;

  TNote = record
    Id: string;
    Content: string;
    CreatedAt: string;
    UpdatedAt: string;
    Revision: Integer;
    Topics: array of string;
    Deleted: Boolean;
  end;
  TNoteArray = array of TNote;

  { Site wiki (API 1.0.0, read-only). }
  TWikiPage = record
    Slug: string;
    Title: string;
    Content: string;   // markdown; '' for a list row that doesn't carry it
    UpdatedAt: string;
  end;
  TWikiPageArray = array of TWikiPage;

  TWikiRevision = record
    RevisionNumber: Integer;
    AuthorUsername: string;
    Content: string;
    CreatedAt: string;
  end;
  TWikiRevisionArray = array of TWikiRevision;

  { Tarot readings (API 1.0.0 REST surface; distinct from the cIRC /tarot
    chat command). A reading draws three cards: past, present, future. }
  TTarotCard = record
    Position: string; // 'past' / 'present' / 'future'
    CardId: string;
    Name: string;
    Reversed: Boolean;
    Fortune: string;
    Image: string;
    Keywords: array of string;
    Meaning: string;
  end;
  TTarotCardArray = array of TTarotCard;

  TTarotReading = record
    Id: string;
    Question: string;
    CreatedAt: string;
    Cards: TTarotCardArray;
  end;
  TTarotReadingArray = array of TTarotReading;

function ParseEntry(o: TJSONObject): TEntry;
function ParseEntryArray(a: TJSONArray): TEntryArray;
function ParseReply(o: TJSONObject): TReply;
function ParseReplyArray(a: TJSONArray): TReplyArray;
function ParseNotification(o: TJSONObject): TNotification;
function ParseNotificationArray(a: TJSONArray): TNotificationArray;

{ A human-readable phrase for what the actor did, e.g. "replied to your entry". }
function NotificationPhrase(const n: TNotification): string;

{ An event time as its author wrote it, e.g. 'Thu 24 Dec 2026 20:00 (UTC+1)'. }
function EventTimeAtOffset(const isoUtc: string; offsetMin: Integer): string;
{ The same instant in this machine's time zone (DST-aware for that date). }
function EventTimeLocal(const isoUtc: string): string;
{ Split into lines (LF or CRLF), keeping spacing: for verbatim ASCII art. }
function SplitLines(const s: string): TStringArray;

function ParseRoom(o: TJSONObject): TRoom;
function ParseRoomArray(a: TJSONArray): TRoomArray;
function ParseChatMessage(o: TJSONObject): TChatMessage;
function ParseChatMessageArray(a: TJSONArray): TChatMessageArray;
function ParseConversation(o: TJSONObject): TConversation;
function ParseConversationArray(a: TJSONArray): TConversationArray;
function ParseGuild(o: TJSONObject): TGuild;
function ParseGuildArray(a: TJSONArray): TGuildArray;
function ParseGuildMember(o: TJSONObject): TGuildMember;
function ParseGuildMemberArray(a: TJSONArray): TGuildMemberArray;
function ParseNote(o: TJSONObject): TNote;
function ParseNoteArray(a: TJSONArray): TNoteArray;
function ParseWikiPage(o: TJSONObject): TWikiPage;
function ParseWikiPageArray(a: TJSONArray): TWikiPageArray;
function ParseWikiRevision(o: TJSONObject): TWikiRevision;
function ParseWikiRevisionArray(a: TJSONArray): TWikiRevisionArray;
function ParseTarotReading(o: TJSONObject): TTarotReading;
function ParseTarotReadingArray(a: TJSONArray): TTarotReadingArray;

{ Format a millisecond epoch as local HH:MM. }
function MsToLocalHM(ms: Int64): string;
{ Relative age of a millisecond epoch ("now", "5m", "3h", "2d"). }
function RelativeTimeMs(ms: Int64): string;

{ A one-line summary for a feed row: the title, else the first meaningful line
  of the content. }
function EntrySummary(const e: TEntry): string;

{ EntrySummary, but masked to "CW: <warning>" when the entry carries an author
  content warning (API 0.9.0) — so a list teaser doesn't spoil the title/first
  line. Deleted entries keep their "[deleted]" summary. }
function ListSummary(const e: TEntry): string;

{ Feed/list summary with NSFW read-side handling: masked to "[NSFW hidden]" when
  filtering is on, else prefixed "[NSFW] "; a content warning (ListSummary) takes
  precedence over the "[NSFW] " label; plain otherwise. }
function FeedSummary(const e: TEntry; filterNSFW: Boolean): string;

{ A one-line label for an attachment (audio track, image, …). }
function AttachmentSummary(const a: TAttachment): string;

{ "now", "5m", "3h", "2d", "6w", else an ISO date. Best-effort. }
function RelativeTime(const isoUtc: string): string;

{ Decode HTML entities (&amp; &lt; &#39; …) into plain UTF-8 text. }
function DecodeEntities(const s: string): string;

const
  { How many extra empty pages one load will step over before giving up. }
  MAX_EMPTY_PAGE_SKIPS = 5;

{ API 0.9.9: a page of entries/threads/replies can be empty and still carry a
  cursor (e.g. every item on it was filtered out), so an empty page is not the
  end. True when the page just fetched was empty, there is more behind it, it
  didn't fail, and `tries` pages haven't already been spent. }
function SkipEmptyPage(pageLen: Integer; const nextCursor, err: string;
  tries: Integer): Boolean;

{ Parse a decimal coordinate (a '.' decimal point, locale-independent) and check
  it falls within [lo, hi]. Returns False on non-numeric input or out of range. }
function ParseCoord(const s: string; lo, hi: Double; out v: Double): Boolean;

{ Parse a "lat, long" pair (comma- or whitespace-separated, as pasted from a map)
  into lat (-90..90) and lon (-180..180). False unless both parse and are in range. }
function ParseLatLon(const s: string; out lat, lon: Double): Boolean;

implementation

uses
  DateUtils, base64, ctypes;

{ Encode a Unicode codepoint as UTF-8 bytes. }
function CpToUtf8(cp: Cardinal): string;
begin
  if cp <= $7F then
    Result := Chr(cp)
  else if cp <= $7FF then
    Result := Chr($C0 or (cp shr 6)) + Chr($80 or (cp and $3F))
  else if cp <= $FFFF then
    Result := Chr($E0 or (cp shr 12)) + Chr($80 or ((cp shr 6) and $3F)) +
      Chr($80 or (cp and $3F))
  else
    Result := Chr($F0 or (cp shr 18)) + Chr($80 or ((cp shr 12) and $3F)) +
      Chr($80 or ((cp shr 6) and $3F)) + Chr($80 or (cp and $3F));
end;

{ Decode the HTML entities the API escapes content with, into plain UTF-8 text.
  Handles the named entities we actually see plus numeric (&#NN; / &#xHH;). }
function DecodeEntities(const s: string): string;
var
  i, j, code: Integer;
  name, lname: string;
begin
  Result := '';
  i := 1;
  while i <= Length(s) do
  begin
    if s[i] = '&' then
    begin
      j := i + 1;
      while (j <= Length(s)) and (j - i <= 12) and (s[j] <> ';') and
            (s[j] <> ' ') and (s[j] <> '&') do
        Inc(j);
      if (j <= Length(s)) and (s[j] = ';') then
      begin
        name := Copy(s, i + 1, j - i - 1);
        lname := LowerCase(name);
        if lname = 'amp' then Result := Result + '&'
        else if lname = 'lt' then Result := Result + '<'
        else if lname = 'gt' then Result := Result + '>'
        else if lname = 'quot' then Result := Result + '"'
        else if lname = 'apos' then Result := Result + ''''
        else if lname = 'nbsp' then Result := Result + ' '
        else if (Length(name) >= 2) and (name[1] = '#') then
        begin
          if (name[2] = 'x') or (name[2] = 'X') then
          begin
            if TryStrToInt('$' + Copy(name, 3, Length(name) - 2), code) then
              Result := Result + CpToUtf8(Cardinal(code))
            else
              Result := Result + '&' + name + ';';
          end
          else if TryStrToInt(Copy(name, 2, Length(name) - 1), code) then
            Result := Result + CpToUtf8(Cardinal(code))
          else
            Result := Result + '&' + name + ';';
        end
        else
          Result := Result + '&' + name + ';'; // unknown: leave as-is
        i := j + 1;
        Continue;
      end;
    end;
    Result := Result + s[i];
    Inc(i);
  end;
end;

function ParseEntry(o: TJSONObject): TEntry;
var
  td: TJSONData;
  t: TJSONArray;
  ao: TJSONObject;
  i, k: Integer;
begin
  // Clear the managed array fields: ParseEntryArray reuses one result temporary
  // across iterations, and these are only set when their JSON field is present —
  // so an absent field would otherwise keep the previous entry's data.
  Result.Topics := nil;
  Result.Attachments := nil;
  Result.PostId := o.Get('postId', '');
  Result.AuthorId := o.Get('authorId', '');
  Result.AuthorUsername := o.Get('authorUsername', '');
  Result.Title := DecodeEntities(o.Get('title', ''));
  Result.Slug := o.Get('slug', '');
  Result.Content := DecodeEntities(o.Get('content', ''));
  Result.CreatedAt := o.Get('createdAt', '');
  Result.EditedAt := o.Get('editedAt', '');
  Result.RepliesCount := o.Get('repliesCount', 0);
  Result.BookmarksCount := o.Get('bookmarksCount', 0);
  Result.IsNSFW := o.Get('isNSFW', False);
  Result.ContentWarning := DecodeEntities(o.Get('contentWarning', ''));
  Result.RepliesDisabled := o.Get('repliesDisabled', False);
  // Always assigned, for the same reused-temporary reason as above.
  Result.HasEvent := False;
  Result.EventTitle := '';
  Result.EventLocation := '';
  Result.EventLink := '';
  Result.EventStartAt := '';
  Result.EventEndAt := '';
  Result.EventUtcOffset := 0;
  td := o.Find('event');
  if (td <> nil) and (td is TJSONObject) then
  begin
    ao := TJSONObject(td);
    Result.HasEvent := True;
    Result.EventTitle := DecodeEntities(ao.Get('title', ''));
    Result.EventLocation := DecodeEntities(ao.Get('location', ''));
    Result.EventLink := ao.Get('link', '');
    Result.EventStartAt := ao.Get('startAt', '');
    Result.EventEndAt := ao.Get('endAt', '');
    Result.EventUtcOffset := ao.Get('utcOffsetMinutes', 0);
  end;
  Result.IsPublic := o.Get('isPublic', False);
  Result.Deleted := o.Get('deleted', False);
  td := o.Find('topics');
  if (td <> nil) and (td is TJSONArray) then
  begin
    t := TJSONArray(td);
    SetLength(Result.Topics, t.Count);
    for i := 0 to t.Count - 1 do
      Result.Topics[i] := t.Items[i].AsString;
  end;
  // Attachments: audio (jukebox) and images; shape read defensively.
  td := o.Find('attachments');
  if (td <> nil) and (td is TJSONArray) then
  begin
    t := TJSONArray(td);
    for i := 0 to t.Count - 1 do
      if t.Items[i] is TJSONObject then
      begin
        ao := TJSONObject(t.Items[i]);
        k := Length(Result.Attachments);
        SetLength(Result.Attachments, k + 1);
        Result.Attachments[k].Kind := ao.Get('type', '');
        Result.Attachments[k].Origin := ao.Get('origin', '');
        Result.Attachments[k].Src := ao.Get('src', ao.Get('url', ao.Get('imageUrl', '')));
        Result.Attachments[k].Artist := DecodeEntities(ao.Get('artist', ''));
        Result.Attachments[k].Title := DecodeEntities(ao.Get('title', ''));
        Result.Attachments[k].Genre := ao.Get('genre', '');
      end;
  end;
end;

function ParseEntryArray(a: TJSONArray): TEntryArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseEntry(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseReply(o: TJSONObject): TReply;
begin
  Result.ReplyId := o.Get('replyId', '');
  Result.PostId := o.Get('postId', '');
  Result.ParentReplyId := o.Get('parentReplyId', '');
  Result.AuthorId := o.Get('authorId', '');
  Result.AuthorUsername := o.Get('authorUsername', '');
  Result.Content := DecodeEntities(o.Get('content', ''));
  Result.CreatedAt := o.Get('createdAt', '');
  Result.EditedAt := o.Get('editedAt', '');
  Result.Deleted := o.Get('deleted', False);
end;

function ParseReplyArray(a: TJSONArray): TReplyArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseReply(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseNotification(o: TJSONObject): TNotification;
var
  m: TJSONData;
  mo: TJSONObject;
begin
  Result.Id := o.Get('id', '');
  Result.NType := o.Get('type', '');
  Result.ActorUsername := o.Get('actorUsername', '');
  Result.TargetId := o.Get('targetId', '');
  Result.TargetType := o.Get('targetType', '');
  Result.CreatedAt := o.Get('createdAt', '');
  Result.Read := o.Get('read', False);
  // Cleared first: an item without metadata must not inherit the previous one's.
  Result.MetaPostSlug := '';
  Result.MetaAuthorUsername := '';
  Result.MetaReplyId := '';
  Result.MetaEventTitle := '';
  m := o.Find('metadata');
  if (m <> nil) and (m is TJSONObject) then
  begin
    mo := TJSONObject(m);
    Result.MetaPostSlug := mo.Get('postSlug', '');
    Result.MetaAuthorUsername := mo.Get('authorUsername', '');
    Result.MetaReplyId := mo.Get('replyId', '');
    Result.MetaEventTitle := DecodeEntities(mo.Get('eventTitle', ''));
  end;
end;

function ParseNotificationArray(a: TJSONArray): TNotificationArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseNotification(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function NotificationPhrase(const n: TNotification): string;
begin
  case n.NType of
    'reply': Result := 'replied to your entry';
    'thread_reply': Result := 'replied to a thread you watch';
    'new_follower': Result := 'followed you';
    'unfollowed': Result := 'unfollowed you';
    'bookmark': Result := 'bookmarked your post';
    'new_post_following': Result := 'posted a new entry';
    'new_post_friend': Result := 'posted a new entry';
    'post_mention': Result := 'mentioned you in an entry';
    'reply_mention': Result := 'mentioned you in a reply';
    'poke': Result := 'poked you';
    'chat_mention': Result := 'mentioned you in chat';
    'dm_message': Result := 'sent you a C-Mail';
    'gift_received': Result := 'sent you a gift';
    'gift_sent': Result := 'received your gift';
    'guild_new_thread': Result := 'started a guild thread';
    'supporter_granted': Result := 'granted you supporter';
    'supporter_removed': Result := 'removed your supporter';
    'hacker_granted': Result := 'granted you hacker';
    'hacker_removed': Result := 'removed your hacker';
    'system_ban': Result := 'system: account action';
    'event_attending': Result := 'is attending your event';
    'event_starting': Result := 'has an event starting';
    'event_rescheduled': Result := 'rescheduled an event';
    'event_cancelled': Result := 'cancelled an event';
  else
    Result := StringReplace(n.NType, '_', ' ', [rfReplaceAll]);
  end;
  if n.MetaEventTitle <> '' then
    Result := Result + ': ' + n.MetaEventTitle;
end;

function ParseRoom(o: TJSONObject): TRoom;
begin
  Result.Id := o.Get('id', '');
  Result.Slug := o.Get('slug', '');
  Result.Name := o.Get('name', '');
  Result.LastMessageAt := o.Get('lastMessageAt', Int64(0));
  Result.SortOrder := o.Get('sortOrder', 0);
  Result.OnlineCount := o.Get('onlineCount', 0);
end;

function ParseRoomArray(a: TJSONArray): TRoomArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseRoom(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

{ Whether a message's `style` is (or includes) "art". `style` is a string or an
  array of style names. }
function StyleHasArt(o: TJSONObject): Boolean;
var
  sd: TJSONData;
  a: TJSONArray;
  i: Integer;
begin
  Result := False;
  sd := o.Find('style');
  if sd = nil then
    Exit;
  if sd.JSONType = jtString then
    Result := LowerCase(sd.AsString) = 'art'
  else if sd is TJSONArray then
  begin
    a := TJSONArray(sd);
    for i := 0 to a.Count - 1 do
      if (a.Items[i].JSONType = jtString) and (LowerCase(a.Items[i].AsString) = 'art') then
        Exit(True);
  end;
end;

function ParseChatMessage(o: TJSONObject): TChatMessage;
var
  raw: string;
begin
  Result.Id := o.Get('id', '');
  // cIRC uses userId/username; C-Mail uses senderId/senderUsername.
  Result.UserId := o.Get('userId', o.Get('senderId', ''));
  Result.Username := o.Get('username', o.Get('senderUsername', ''));
  Result.Timestamp := o.Get('timestamp', Int64(0));
  Result.IsChatAdmin := o.Get('isChatAdmin', False);
  Result.IsAction := o.Get('isAction', False);
  Result.Deleted := o.Get('deleted', False);
  Result.ImageUrl := o.Get('imageUrl', '');
  Result.GifUrl := o.Get('gifUrl', '');
  raw := o.Get('content', '');
  // A /art message stores its content base64-encoded (deletion strips the style).
  Result.IsArt := (not Result.Deleted) and StyleHasArt(o);
  if Result.IsArt then
  begin
    try
      Result.Content := DecodeStringBase64(raw); // ASCII art: keep bytes as-is
    except
      Result.Content := raw; // not valid base64 after all
      Result.IsArt := False;
    end;
  end
  else
    Result.Content := DecodeEntities(raw);
end;

function ParseChatMessageArray(a: TJSONArray): TChatMessageArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseChatMessage(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseConversation(o: TJSONObject): TConversation;
var
  ou: TJSONData;
begin
  Result.ConversationId := o.Get('conversationId', '');
  Result.LastMessage := DecodeEntities(o.Get('lastMessage', ''));
  Result.LastMessageAt := o.Get('lastMessageAt', Int64(0));
  Result.UnreadCount := o.Get('unreadCount', 0);
  ou := o.Find('otherUser');
  if (ou <> nil) and (ou is TJSONObject) then
  begin
    Result.OtherUsername := TJSONObject(ou).Get('username', '');
    Result.OtherUserId := TJSONObject(ou).Get('userId', '');
    Result.OtherDeleted := TJSONObject(ou).Get('deleted', False);
  end;
end;

function ParseConversationArray(a: TJSONArray): TConversationArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseConversation(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseGuild(o: TJSONObject): TGuild;
var
  rd: TJSONData;
begin
  Result.Id := o.Get('id', '');
  Result.Name := DecodeEntities(o.Get('name', ''));
  Result.Slug := o.Get('slug', '');
  Result.FounderId := o.Get('founderId', '');
  Result.FounderUsername := o.Get('founderUsername', '');
  Result.Icon := o.Get('icon', '');
  Result.Bio := DecodeEntities(o.Get('bio', ''));
  Result.Link := o.Get('link', '');
  Result.LinkText := o.Get('linkText', '');
  Result.MemberCount := o.Get('memberCount', 0);
  Result.ApprenticeCount := o.Get('apprenticeCount', 0);
  Result.CreatedAt := o.Get('createdAt', '');
  Result.IsMember := o.Get('isMember', False);
  // role is null when the caller isn't a member -- read it defensively.
  rd := o.Find('role');
  if (rd <> nil) and (rd.JSONType = jtString) then
    Result.Role := rd.AsString
  else
    Result.Role := '';
end;

function ParseGuildArray(a: TJSONArray): TGuildArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseGuild(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseGuildMember(o: TJSONObject): TGuildMember;
begin
  Result.Username := o.Get('username', '');
  Result.DisplayName := DecodeEntities(o.Get('displayName', ''));
  Result.Role := o.Get('role', '');
  Result.JoinedAt := o.Get('joinedAt', '');
end;

function ParseGuildMemberArray(a: TJSONArray): TGuildMemberArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseGuildMember(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseNote(o: TJSONObject): TNote;
var
  td: TJSONData;
  t: TJSONArray;
  i: Integer;
begin
  Result.Topics := nil; // reset: the result temp is reused across ParseNoteArray
  Result.Id := o.Get('id', o.Get('noteId', ''));
  Result.Content := DecodeEntities(o.Get('content', ''));
  Result.CreatedAt := o.Get('createdAt', '');
  Result.UpdatedAt := o.Get('updatedAt', o.Get('createdAt', ''));
  Result.Revision := o.Get('revision', o.Get('revisionNumber', 0));
  Result.Deleted := o.Get('deleted', False);
  td := o.Find('topics');
  if (td <> nil) and (td is TJSONArray) then
  begin
    t := TJSONArray(td);
    SetLength(Result.Topics, t.Count);
    for i := 0 to t.Count - 1 do
      Result.Topics[i] := t.Items[i].AsString;
  end;
end;

function ParseNoteArray(a: TJSONArray): TNoteArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseNote(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseWikiPage(o: TJSONObject): TWikiPage;
begin
  Result.Slug := o.Get('slug', '');
  Result.Title := DecodeEntities(o.Get('title', Result.Slug));
  Result.Content := DecodeEntities(o.Get('content', ''));
  Result.UpdatedAt := o.Get('updatedAt', o.Get('createdAt', ''));
end;

function ParseWikiPageArray(a: TJSONArray): TWikiPageArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseWikiPage(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function ParseWikiRevision(o: TJSONObject): TWikiRevision;
begin
  Result.RevisionNumber := o.Get('revisionNumber', o.Get('revision', 0));
  Result.AuthorUsername := o.Get('authorUsername', o.Get('username', ''));
  Result.Content := DecodeEntities(o.Get('content', ''));
  Result.CreatedAt := o.Get('createdAt', o.Get('updatedAt', ''));
end;

function ParseWikiRevisionArray(a: TJSONArray): TWikiRevisionArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseWikiRevision(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

const
  TAROT_POSITIONS: array[0..2] of string = ('past', 'present', 'future');

function ParseTarotCard(o: TJSONObject; const defaultPosition: string): TTarotCard;
var
  kd: TJSONData;
  k: TJSONArray;
  i: Integer;
begin
  Result.Keywords := nil; // reset: the result temp is reused across the cards array
  Result.Position := o.Get('position', defaultPosition);
  Result.CardId := o.Get('id', o.Get('cardId', ''));
  Result.Name := DecodeEntities(o.Get('name', ''));
  Result.Reversed := o.Get('reversed', False);
  Result.Fortune := DecodeEntities(o.Get('fortune', ''));
  Result.Image := o.Get('image', '');
  Result.Meaning := DecodeEntities(o.Get('meaning', ''));
  kd := o.Find('keywords');
  if (kd <> nil) and (kd is TJSONArray) then
  begin
    k := TJSONArray(kd);
    SetLength(Result.Keywords, k.Count);
    for i := 0 to k.Count - 1 do
      Result.Keywords[i] := k.Items[i].AsString;
  end;
end;

function ParseTarotReading(o: TJSONObject): TTarotReading;
var
  cd: TJSONData;
  c: TJSONArray;
  i, n: Integer;
  pos: string;
begin
  Result.Cards := nil; // reset: the result temp is reused across ParseTarotReadingArray
  Result.Id := o.Get('id', o.Get('readingId', ''));
  Result.Question := DecodeEntities(o.Get('question', ''));
  Result.CreatedAt := o.Get('createdAt', '');
  cd := o.Find('cards');
  if (cd <> nil) and (cd is TJSONArray) then
  begin
    c := TJSONArray(cd);
    n := 0;
    SetLength(Result.Cards, c.Count);
    for i := 0 to c.Count - 1 do
      if c.Items[i] is TJSONObject then
      begin
        if i <= High(TAROT_POSITIONS) then
          pos := TAROT_POSITIONS[i]
        else
          pos := '';
        Result.Cards[n] := ParseTarotCard(TJSONObject(c.Items[i]), pos);
        Inc(n);
      end;
    SetLength(Result.Cards, n);
  end;
end;

function ParseTarotReadingArray(a: TJSONArray): TTarotReadingArray;
var
  i, n: Integer;
begin
  SetLength(Result, 0);
  if a = nil then
    Exit;
  n := 0;
  SetLength(Result, a.Count);
  for i := 0 to a.Count - 1 do
    if a.Items[i] is TJSONObject then
    begin
      Result[n] := ParseTarotReading(TJSONObject(a.Items[i]));
      Inc(n);
    end;
  SetLength(Result, n);
end;

function MsToLocalHM(ms: Int64): string;
begin
  if ms <= 0 then
    Exit('');
  Result := FormatDateTime('hh:nn', UniversalTimeToLocal(UnixToDateTime(ms div 1000)));
end;

function RelativeTimeMs(ms: Int64): string;
var
  dt, nowUtc: TDateTime;
  secs: Int64;
begin
  if ms <= 0 then
    Exit('');
  dt := UnixToDateTime(ms div 1000);
  nowUtc := LocalTimeToUniversal(Now);
  secs := Round((nowUtc - dt) * 86400.0);
  if secs < 45 then
    Result := 'now'
  else if secs < 3600 then
    Result := IntToStr(secs div 60) + 'm'
  else if secs < 86400 then
    Result := IntToStr(secs div 3600) + 'h'
  else
    Result := IntToStr(secs div 86400) + 'd';
end;

function AttachmentSummary(const a: TAttachment): string;
var
  body: string;
begin
  if LowerCase(a.Kind) = 'audio' then
  begin
    body := Trim(a.Title);
    if a.Artist <> '' then
      if body <> '' then
        body := body + ' — ' + a.Artist
      else
        body := a.Artist;
    if body = '' then
      body := '(audio)';
    Result := '🎵 ' + body;
  end
  else if LowerCase(a.Kind) = 'image' then
    Result := '🖼 image'
  else if a.Kind <> '' then
    Result := '📎 ' + a.Kind
  else
    Result := '📎 attachment';
end;

function EntrySummary(const e: TEntry): string;
var
  p: Integer;
  s: string;
begin
  if e.Deleted then
    Exit('[deleted]');
  if Trim(e.Title) <> '' then
    Exit(Trim(e.Title));
  s := e.Content;
  // First line only.
  p := Pos(#10, s);
  if p > 0 then
    s := Copy(s, 1, p - 1);
  p := Pos(#13, s);
  if p > 0 then
    s := Copy(s, 1, p - 1);
  s := Trim(s);
  // Strip a leading markdown marker so the row reads cleanly.
  while (s <> '') and (s[1] in ['#', '>', '-', '*', ' ']) do
    Delete(s, 1, 1);
  if Trim(s) = '' then
  begin
    if Length(e.Attachments) > 0 then
      Exit(AttachmentSummary(e.Attachments[0])); // e.g. a music-only post
    Exit('(no title)');
  end;
  Result := Trim(s);
end;

function ListSummary(const e: TEntry): string;
begin
  if (not e.Deleted) and (Trim(e.ContentWarning) <> '') then
    Exit('CW: ' + e.ContentWarning);
  Result := EntrySummary(e);
end;

function FeedSummary(const e: TEntry; filterNSFW: Boolean): string;
begin
  if e.IsNSFW and filterNSFW then
    Exit('[NSFW hidden]');
  Result := ListSummary(e);
  // Don't stack "[NSFW] " onto a "CW: " line; the warning already masks it.
  if e.IsNSFW and (Trim(e.ContentWarning) = '') then
    Result := '[NSFW] ' + Result;
end;

function ParseIsoUtc(const s: string; out dt: TDateTime): Boolean;
var
  yy, mm, dd, hh, nn, ss: Integer;
begin
  Result := False;
  if Length(s) < 19 then
    Exit;
  if not TryStrToInt(Copy(s, 1, 4), yy) then Exit;
  if not TryStrToInt(Copy(s, 6, 2), mm) then Exit;
  if not TryStrToInt(Copy(s, 9, 2), dd) then Exit;
  if not TryStrToInt(Copy(s, 12, 2), hh) then Exit;
  if not TryStrToInt(Copy(s, 15, 2), nn) then Exit;
  if not TryStrToInt(Copy(s, 18, 2), ss) then Exit;
  if not TryEncodeDateTime(yy, mm, dd, hh, nn, ss, 0, dt) then Exit;
  Result := True;
end;

type
  TCTm = record
    sec, min, hour, mday, mon, year, wday, yday, isdst: cint;
    gmtoff: clong;
    zone: PAnsiChar;
  end;

function c_localtime_r(timep: pclong; var res: TCTm): Pointer; cdecl;
  external 'c' name 'localtime_r';

function FormatEventTime(dt: TDateTime): string;
begin
  Result := FormatDateTime('ddd d mmm yyyy hh:nn', dt);
end;

function EventTimeAtOffset(const isoUtc: string; offsetMin: Integer): string;
var
  dt: TDateTime;
  zone: string;
begin
  if not ParseIsoUtc(isoUtc, dt) then
    Exit(isoUtc);
  zone := 'UTC';
  if offsetMin <> 0 then
  begin
    if offsetMin > 0 then zone := zone + '+' else zone := zone + '-';
    zone := zone + IntToStr(Abs(offsetMin) div 60);
    if Abs(offsetMin) mod 60 <> 0 then
      zone := zone + Format(':%.2d', [Abs(offsetMin) mod 60]);
  end;
  Result := FormatEventTime(IncMinute(dt, offsetMin)) + ' (' + zone + ')';
end;

function EventTimeLocal(const isoUtc: string): string;
var
  dt: TDateTime;
  t: clong;
  tm: TCTm;
begin
  if not ParseIsoUtc(isoUtc, dt) then
    Exit(isoUtc);
  // localtime_r, not UniversalTimeToLocal: the latter applies today's offset,
  // which is wrong for a date on the other side of a DST change.
  t := DateTimeToUnix(dt);
  if c_localtime_r(@t, tm) = nil then
    Exit(isoUtc);
  Result := FormatEventTime(IncSecond(dt, tm.gmtoff));
end;

function SplitLines(const s: string): TStringArray;
var
  i: Integer;
begin
  Result := s.Split([#10]);
  for i := 0 to High(Result) do
    if (Result[i] <> '') and (Result[i][Length(Result[i])] = #13) then
      SetLength(Result[i], Length(Result[i]) - 1);
end;

function RelativeTime(const isoUtc: string): string;
var
  dt, nowUtc: TDateTime;
  secs: Int64;
begin
  if not ParseIsoUtc(isoUtc, dt) then
    Exit(Copy(isoUtc, 1, 10));
  nowUtc := LocalTimeToUniversal(Now);
  secs := Round((nowUtc - dt) * 86400.0);
  if secs < 45 then
    Result := 'now'
  else if secs < 3600 then
    Result := IntToStr(secs div 60) + 'm'
  else if secs < 86400 then
    Result := IntToStr(secs div 3600) + 'h'
  else if secs < 7 * 86400 then
    Result := IntToStr(secs div 86400) + 'd'
  else if secs < 365 * 86400 then
    Result := IntToStr(secs div (7 * 86400)) + 'w'
  else
    Result := Copy(isoUtc, 1, 10);
end;

function SkipEmptyPage(pageLen: Integer; const nextCursor, err: string;
  tries: Integer): Boolean;
begin
  Result := (pageLen = 0) and (nextCursor <> '') and (err = '') and
    (tries < MAX_EMPTY_PAGE_SKIPS);
end;

function ParseCoord(const s: string; lo, hi: Double; out v: Double): Boolean;
var
  fs: TFormatSettings;
begin
  v := 0;
  // Force a '.' decimal and no thousands grouping so parsing doesn't depend on
  // the user's locale (where ',' might otherwise be the decimal separator).
  fs := DefaultFormatSettings;
  fs.DecimalSeparator := '.';
  fs.ThousandSeparator := #0;
  Result := TryStrToFloat(Trim(s), v, fs) and (v >= lo) and (v <= hi);
end;

function ParseLatLon(const s: string; out lat, lon: Double): Boolean;
var
  t, a, b: string;
  p: Integer;
begin
  Result := False;
  lat := 0;
  lon := 0;
  t := Trim(s);
  // Split on a comma if present (the usual map format), else on the first space.
  p := Pos(',', t);
  if p = 0 then
    p := Pos(' ', t);
  if p = 0 then
    Exit; // need two values
  a := Trim(Copy(t, 1, p - 1));
  b := Trim(Copy(t, p + 1, MaxInt));
  Result := ParseCoord(a, -90, 90, lat) and ParseCoord(b, -180, 180, lon);
end;

end.
