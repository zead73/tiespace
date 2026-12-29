unit CsJukebox;

(* The jukebox (feed key J): entries with an audio attachment, newest first,
   optionally narrowed to one genre (GET /v1/posts?audio=1 / ?genre=, API 0.9.7).
   `o` plays or stops the selected track in the background; Enter opens the
   thread. NSFW (when filtered) and content-warning entries are masked and don't
   play from the list: open the thread to reveal them. *)

{$mode objfpc}{$H+}

interface

uses
  CsSession;

procedure RunJukebox(sess: TCsSession);

implementation

uses
  SysUtils, fpjson, ncurses, CsHttp, CsModels, CsUI, CsThread, CsPlayer, Csearch;

const
  PAGE = 20;

function FetchTracks(sess: TCsSession; const genre, cursor: string;
  out nextCursor, err: string): TEntryArray;
var
  env: TJSONObject;
  d: TJSONData;
  path: string;
begin
  SetLength(Result, 0);
  nextCursor := '';
  err := '';
  path := '/v1/posts?limit=' + IntToStr(PAGE) + '&audio=1';
  if genre <> '' then
    path := path + '&genre=' + UrlEncode(genre);
  if cursor <> '' then
    path := path + '&cursor=' + cursor;
  try
    env := sess.Client.GetJSONObj(path);
    try
      d := env.Find('data');
      if d is TJSONArray then
        Result := ParseEntryArray(TJSONArray(d));
      nextCursor := env.Get('cursor', '');
    finally
      env.Free;
    end;
  except
    on E: ECsApi do err := '[' + E.Code + '] ' + E.Message;
    on E: Exception do err := E.Message;
  end;
end;

{ Index of the entry's first playable audio attachment, or -1. }
function AudioIndex(const e: TEntry): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(e.Attachments) do
    if (LowerCase(e.Attachments[i].Kind) = 'audio') and (e.Attachments[i].Src <> '') then
      Exit(i);
end;

procedure RunJukebox(sess: TCsSession);
var
  entries: TEntryArray;
  genre, cursor, nextCursor, err, note: string;
  sel, top, visible, key: Integer;

  function Masked(const e: TEntry): Boolean;
  begin
    Result := (sess.FilterNSFW and e.IsNSFW) or (Trim(e.ContentWarning) <> '');
  end;

  procedure LoadMore; forward;

  procedure LoadFirst;
  begin
    entries := FetchTracks(sess, genre, '', nextCursor, err);
    cursor := nextCursor;
    sel := 0;
    top := 0;
    if Length(entries) = 0 then
      LoadMore;
  end;

  procedure LoadMore;
  var
    page: TEntryArray;
    oldLen, k, tries: Integer;
  begin
    tries := 0;
    while cursor <> '' do
    begin
      page := FetchTracks(sess, genre, cursor, nextCursor, err);
      if err <> '' then
        Exit; // keep the cursor so it can be retried
      Inc(tries);
      oldLen := Length(entries);
      SetLength(entries, oldLen + Length(page));
      for k := 0 to High(page) do
        entries[oldLen + k] := page[k];
      cursor := nextCursor;
      if not SkipEmptyPage(Length(page), cursor, err, tries) then
        Break;
    end;
  end;

  procedure RenderRow(y: Integer; const e: TEntry; selected: Boolean);
  var
    a, sumX, sumW, genreW, rightX: Integer;
    author, track, gen, age: string;
    pair: Integer;
  begin
    author := '@' + e.AuthorUsername;
    gen := '';
    a := AudioIndex(e);
    if e.Deleted or Masked(e) then
      track := FeedSummary(e, sess.FilterNSFW)
    else if a >= 0 then
    begin
      track := AttachmentSummary(e.Attachments[a]);
      gen := e.Attachments[a].Genre;
    end
    else
      track := ListSummary(e);
    age := RelativeTime(e.CreatedAt);
    sumX := 19;
    rightX := ScreenCols - VisibleWidth(age) - 1;
    genreW := 0;
    if ScreenCols >= 70 then
      genreW := 18;
    sumW := rightX - sumX - genreW - 1;
    if sumW < 4 then
      sumW := 4;
    if selected then
    begin
      DrawBar(y, cpSelect, '');
      DrawText(y, 0, cpSelect, '›');
      pair := cpSelect;
    end
    else
      pair := cpText;
    if selected then
      DrawText(y, 2, cpSelect, PadOrTrunc(author, 16), True)
    else
      DrawText(y, 2, cpAccent, PadOrTrunc(author, 16), True);
    DrawText(y, sumX, pair, PadOrTrunc(track, sumW));
    if not selected then
      pair := cpMeta;
    if genreW > 0 then
      DrawText(y, sumX + sumW + 1, pair, PadOrTrunc(gen, genreW - 1));
    if rightX > 0 then
      DrawText(y, rightX, pair, age);
  end;

  procedure Redraw;
  var
    i, idx: Integer;
    title, more: string;
  begin
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    if sel > High(entries) then
      sel := High(entries);
    if sel < 0 then
      sel := 0;
    if sel < top then
      top := sel;
    if sel >= top + visible then
      top := sel - visible + 1;
    if top < 0 then
      top := 0;
    UIErase;
    title := ' tiespace   ·   jukebox';
    if genre <> '' then
      title := title + '   ·   ' + genre;
    if IsPlaying then
      title := title + '   ·   ▶ ' + NowPlaying;
    DrawBar(0, cpHeader, title);
    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(entries) then
        RenderRow(1 + i, entries[idx], idx = sel);
    end;
    if err <> '' then
      DrawBar(ScreenRows - 1, cpError, ' ' + err + '    (r retry · q back)')
    else if note <> '' then
      DrawBar(ScreenRows - 1, cpAccent, ' ' + note)
    else if Length(entries) = 0 then
      DrawBar(ScreenRows - 1, cpStatus, ' no tracks   ·   f genre · q back')
    else
    begin
      more := '';
      if cursor <> '' then
        more := '+';
      DrawBar(ScreenRows - 1, cpStatus,
        Format(' %d/%d%s · o play/stop · Enter open · f genre · r reload · q back',
        [sel + 1, Length(entries), more]));
    end;
    UIRefresh;
  end;

  procedure Toggle;
  var
    a: Integer;
    url, lbl: string;
  begin
    if (sel < 0) or (sel > High(entries)) then
      Exit;
    a := AudioIndex(entries[sel]);
    if (a >= 0) and IsPlaying and (PlayingUrl = entries[sel].Attachments[a].Src) then
    begin
      StopAudio;
      note := 'Stopped.';
    end
    else if entries[sel].Deleted or (a < 0) then
      note := 'Nothing to play here.'
    else if Masked(entries[sel]) then
      note := 'Hidden entry: press Enter and reveal it first.'
    else
    begin
      url := entries[sel].Attachments[a].Src;
      lbl := AttachmentSummary(entries[sel].Attachments[a]);
      if PlayAudio(url, lbl) then
        note := 'Playing ▶ ' + lbl
      else
        err := 'Could not start mpv (need mpv + yt-dlp on PATH).';
    end;
  end;

  procedure PickGenre;
  var
    g: string;
  begin
    if UIPromptLine('Genre (empty for all):', g, genre) then
    begin
      genre := Trim(g);
      LoadFirst;
    end;
  end;

begin
  genre := '';
  err := '';
  note := '';
  LoadFirst;
  repeat
    Redraw;
    key := UIGetKey;
    note := '';
    case key of
      Ord('q'), 27, Ord('h'), KEY_LEFT, KEY_BACKSPACE, 127:
        Break;
      Ord('j'), KEY_DOWN:
        if sel < High(entries) then
        begin
          Inc(sel);
          if (cursor <> '') and (sel > High(entries) - 3) then
            LoadMore;
        end;
      Ord('k'), KEY_UP:
        if sel > 0 then
          Dec(sel);
      KEY_NPAGE:
        begin
          sel := sel + visible;
          if (cursor <> '') and (sel > High(entries) - 3) then
            LoadMore;
          if sel > High(entries) then
            sel := High(entries);
        end;
      KEY_PPAGE:
        sel := sel - visible;
      Ord('g'):
        sel := 0;
      Ord('G'):
        sel := High(entries);
      Ord('o'):
        Toggle;
      Ord('f'):
        PickGenre;
      Ord('r'):
        LoadFirst;
      10, 13, KEY_ENTER:
        if (sel >= 0) and (sel <= High(entries)) then
          if RunThread(sess, entries[sel]) then
            LoadFirst;
    end;
  until False;
end;

end.
