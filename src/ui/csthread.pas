unit CsThread;

(* The thread view: read one entry in full plus its replies, as a scrollable
   document. The entry's full content already comes down in the feed payload,
   so we only fetch replies here (GET /v1/posts/:id/replies, oldest first,
   paginated). Content is word-wrapped to the terminal width and re-wrapped on
   resize. Composing replies arrives in a later build. *)

{$mode objfpc}{$H+}

interface

uses
  CsSession, CsModels;

{ Returns True if the feed should reload afterwards (a reply was posted, or the
  entry was deleted). entry is taken by value so an in-place edit can refresh it. }
function RunThread(sess: TCsSession; entry: TEntry): Boolean;

implementation

uses
  SysUtils, fpjson, ncurses, CsHttp, CsUI, CsMarkdown, CsApi, CsRateLimit,
  CsCompose, CsImage, CsProfile, CsPlayer, CsOpen;

const
  PAGE = 50;

function FetchRepliesPage(sess: TCsSession; const postId, cursor: string;
  out nextCursor, err: string): TReplyArray;
var
  env: TJSONObject;
  d: TJSONData;
  path: string;
begin
  SetLength(Result, 0);
  nextCursor := '';
  err := '';
  path := '/v1/posts/' + postId + '/replies?limit=' + IntToStr(PAGE);
  if cursor <> '' then
    path := path + '&cursor=' + cursor;
  try
    env := sess.Client.GetJSONObj(path);
    try
      d := env.Find('data');
      if (d <> nil) and (d is TJSONArray) then
        Result := ParseReplyArray(TJSONArray(d));
      nextCursor := env.Get('cursor', '');
    finally
      env.Free;
    end;
  except
    on E: ECsApi do
      err := '[' + E.Code + '] ' + E.Message;
    on E: Exception do
      err := E.Message;
  end;
end;

function RunThread(sess: TCsSession; entry: TEntry): Boolean;
var
  replies: TReplyArray;
  cursor, nextCursor, err, derr, bmid: string;
  lines: TStyleLines; // each display line is a sequence of styled runs
  lineOwner: array of Integer; // -2 non-selectable, -1 entry, k = reply k
  images: TImageRefs;
  top, visible, key, lastCols, selReply: Integer;
  watching, revealed, errOk: Boolean; // errOk: message is success/info, not an error
  attendKnown, attending, attendOpen: Boolean; // event attendance, when HasEvent
  attendCount: Integer;

  { The entry has a reason to be gated behind a reveal: either an NSFW entry with
    filtering on, or an author content warning (API 0.9.0, always gated). }
  function Gateable: Boolean;
  begin
    Result := (sess.FilterNSFW and entry.IsNSFW) or (Trim(entry.ContentWarning) <> '');
  end;

  { Gateable and not yet revealed -> its title/body/attachments are masked. }
  function Gated: Boolean;
  begin
    Result := Gateable and (not revealed);
  end;

  function MaxTop: Integer;
  begin
    Result := High(lines) - visible + 1;
    if Result < 0 then
      Result := 0;
  end;

  { Append a styled display line (a sequence of runs) with an owner. }
  procedure AddRunsLine(const runs: TStyleRuns; owner: Integer);
  begin
    SetLength(lines, Length(lines) + 1);
    lines[High(lines)] := runs;
    SetLength(lineOwner, Length(lines));
    lineOwner[High(lineOwner)] := owner;
  end;

  { Append a single-style line (headers, meta, dividers). }
  procedure AddLine(const text: string; pair: Integer; bold: Boolean; owner: Integer);
  var
    r: TStyleRuns;
  begin
    SetLength(r, 1);
    r[0].Text := text;
    r[0].Pair := pair;
    r[0].Bold := bold;
    r[0].Underline := False;
    AddRunsLine(r, owner);
  end;

  { A body's markdown lines, each optionally prefixed with an indent run. }
  procedure AddMarkdown(const content, indent: string; owner: Integer; textW: Integer);
  var
    md: TStyleLines;
    r: TStyleRuns;
    k, m: Integer;
  begin
    md := RenderMarkdown(content, textW - Length(indent));
    for k := 0 to High(md) do
    begin
      SetLength(r, 0);
      if indent <> '' then
      begin
        SetLength(r, 1);
        r[0].Text := indent;
        r[0].Pair := cpText;
        r[0].Bold := False;
        r[0].Underline := False;
      end;
      for m := 0 to High(md[k]) do
      begin
        SetLength(r, Length(r) + 1);
        r[High(r)] := md[k][m];
      end;
      AddRunsLine(r, owner);
    end;
  end;

  { Status-bar messages: Info is a success/advisory (calm colour), Fail an
    error (alarming colour). Both show until the next keypress. }
  procedure Info(const m: string);
  begin
    err := m;
    errOk := True;
  end;

  procedure Fail(const m: string);
  begin
    err := m;
    errOk := False;
  end;

  { "   ·   edited" when the item has an editedAt, else ''. }
  function EditedTag(const editedAt: string): string;
  begin
    if Trim(editedAt) <> '' then
      Result := '   ·   edited'
    else
      Result := '';
  end;

  function RepliesTag(disabled: Boolean): string;
  begin
    if disabled then
      Result := '   ·   replies off'
    else
      Result := '';
  end;

  { The entry's visibility word — 'public' (visible without login) or 'private'. }
  function VisWord(isPublic: Boolean): string;
  begin
    if isPublic then
      Result := 'public'
    else
      Result := 'private';
  end;

  function SelAuthor: string;
  begin
    if (selReply >= 0) and (selReply <= High(replies)) then
      Result := replies[selReply].AuthorUsername
    else
      Result := entry.AuthorUsername;
  end;

  { Body text of the selected item (entry or reply). }
  function SelContent: string;
  begin
    if (selReply >= 0) and (selReply <= High(replies)) then
      Result := replies[selReply].Content
    else
      Result := entry.Content;
  end;

  { The first http(s) URL in s — inside a [text](url) link or bare — else ''. }
  function FirstUrl(const s: string): string;
  var
    p, q, n: Integer;
    lower: string;
  begin
    Result := '';
    lower := LowerCase(s);
    p := Pos('https://', lower);
    if p = 0 then
      p := Pos('http://', lower);
    if p = 0 then
      Exit;
    n := Length(s);
    q := p;
    // URL runs until whitespace or a markdown link's closing delimiters.
    while (q <= n) and (s[q] > ' ') and (s[q] <> ')') and (s[q] <> ']')
      and (s[q] <> '>') do
      Inc(q);
    Result := Copy(s, p, q - p);
  end;

  procedure LoadReplies(reset: Boolean);
  var
    page: TReplyArray;
    oldLen, k, tries: Integer;
  begin
    if reset then
    begin
      SetLength(replies, 0);
      cursor := '';
    end;
    tries := 0;
    repeat
      page := FetchRepliesPage(sess, entry.PostId, cursor, nextCursor, err);
      Inc(tries);
      if err <> '' then
        errOk := False; // a load failure is an error
      oldLen := Length(replies);
      SetLength(replies, oldLen + Length(page));
      for k := 0 to High(page) do
        replies[oldLen + k] := page[k];
      cursor := nextCursor;
    until not SkipEmptyPage(Length(page), cursor, err, tries);
  end;

  procedure BuildLines; forward;

  { Wrapped, single-style lines for the entry (event details). }
  procedure AddWrapped(const text: string; pair: Integer; bold: Boolean; textW: Integer);
  var
    w: TTextLines;
    k: Integer;
  begin
    w := WrapText(text, textW);
    for k := 0 to High(w) do
      AddLine(w[k], pair, bold, -1);
  end;

  procedure AddEvent(textW: Integer);
  var
    going: string;
  begin
    AddWrapped('📅 ' + entry.EventTitle, cpAccent, True, textW);
    AddWrapped('   Starts: ' + EventTimeAtOffset(entry.EventStartAt, entry.EventUtcOffset),
      cpText, False, textW);
    AddWrapped('   Your time: ' + EventTimeLocal(entry.EventStartAt), cpMeta, False, textW);
    if entry.EventEndAt <> '' then
    begin
      AddWrapped('   Ends: ' + EventTimeAtOffset(entry.EventEndAt, entry.EventUtcOffset),
        cpText, False, textW);
      AddWrapped('   Your time: ' + EventTimeLocal(entry.EventEndAt), cpMeta, False, textW);
    end;
    if entry.EventLocation <> '' then
      AddWrapped('   Where: ' + entry.EventLocation, cpText, False, textW);
    if entry.EventLink <> '' then
      AddWrapped('   Link: ' + entry.EventLink, cpMeta, False, textW);
    if attendKnown then
    begin
      going := '   ' + IntToStr(attendCount) + ' attending';
      if attending then
        going := going + ' · you are going';
      if not attendOpen then
        going := going + ' · attendance closed';
      AddWrapped(going, cpText, False, textW);
    end;
    AddLine('', cpText, False, -1);
  end;

  procedure LoadAttend;
  var
    aerr: string;
  begin
    attendKnown := entry.HasEvent and
      FetchAttend(sess, entry.PostId, attending, attendOpen, attendCount, aerr);
  end;

  procedure DoAttendToggle;
  var
    aerr: string;
    ok, nowGoing, nowOpen: Boolean;
    n: Integer;
  begin
    if not entry.HasEvent then
      Exit;
    if Gated then
    begin
      Info('Reveal content first (x).');
      Exit;
    end;
    if not attendKnown then
      LoadAttend;
    if not attendKnown then
      Fail('Could not load attendance.')
    else if (not attending) and (not attendOpen) then
      Info('Attendance has closed.')
    else if not Limiter.Check('attend', aerr) then
      Fail(aerr)
    else
    begin
      ok := SetAttend(sess, entry.PostId, not attending, nowGoing, nowOpen, n, aerr);
      if ok then
      begin
        Limiter.Note('attend');
        attending := nowGoing;
        attendOpen := nowOpen;
        attendCount := n;
        BuildLines;
        if attending then
          Info('You are attending.')
        else
          Info('No longer attending.');
      end
      else
        Fail('Attend failed: ' + aerr);
    end;
  end;

  procedure BuildLines;
  var
    i, textW, ac, naudio: Integer;
    topicsLine, head, indent, detail: string;
  begin
    SetLength(lines, 0);
    SetLength(lineOwner, 0);
    SetLength(images, 0);
    if not Gated then // a gated (NSFW/CW) thread exposes no images until revealed
    begin
      AppendImages(images, ExtractImages(entry.Content));
      for i := 0 to High(replies) do
        AppendImages(images, ExtractImages(replies[i].Content));
      // image attachments feed the viewer too
      for i := 0 to High(entry.Attachments) do
        if (LowerCase(entry.Attachments[i].Kind) = 'image') and
           (entry.Attachments[i].Src <> '') then
        begin
          SetLength(images, Length(images) + 1);
          images[High(images)].Alt := '@' + entry.AuthorUsername + ' attachment';
          images[High(images)].Url := entry.Attachments[i].Src;
        end;
    end;
    textW := ScreenCols - 2;
    if textW < 8 then
      textW := 8;

    // Entry header + body (owner -1).
    AddLine('@' + entry.AuthorUsername + '   ·   ' + RelativeTime(entry.CreatedAt)
      + '   ·   ' + VisWord(entry.IsPublic) + EditedTag(entry.EditedAt)
      + RepliesTag(entry.RepliesDisabled),
      cpAccent, True, -1);
    if (not Gated) and (Trim(entry.Title) <> '') then
      AddLine(entry.Title, cpText, True, -1);
    if Length(entry.Topics) > 0 then
    begin
      topicsLine := '';
      for i := 0 to High(entry.Topics) do
        topicsLine := topicsLine + '#' + entry.Topics[i] + '  ';
      AddLine(Trim(topicsLine), cpMeta, False, -1);
    end;
    AddLine('', cpText, False, -1);

    if entry.Deleted then
      AddLine('[deleted]', cpMeta, False, -1)
    else if Gated then
    begin
      if Trim(entry.ContentWarning) <> '' then
        AddLine('⚠ CW: ' + entry.ContentWarning + ' — press x to reveal', cpNsfw, False, -1)
      else
        AddLine('🔞 NSFW content hidden — press x to reveal', cpNsfw, False, -1);
    end
    else
    begin
      if entry.HasEvent then
        AddEvent(textW);
      AddMarkdown(CleanImageMarkdown(entry.Content), '', -1, textW);
      // Non-image attachments (audio tracks) as text; numbered when there's more
      // than one, so o / 1..9 can pick which to play.
      naudio := 0;
      for i := 0 to High(entry.Attachments) do
        if LowerCase(entry.Attachments[i].Kind) = 'audio' then
          Inc(naudio);
      ac := 0;
      for i := 0 to High(entry.Attachments) do
        if LowerCase(entry.Attachments[i].Kind) <> 'image' then
        begin
          AddLine('', cpText, False, -1);
          if LowerCase(entry.Attachments[i].Kind) = 'audio' then
          begin
            Inc(ac);
            if naudio > 1 then
              AddLine(IntToStr(ac) + '  ' + AttachmentSummary(entry.Attachments[i]),
                cpAccent, True, -1)
            else
              AddLine(AttachmentSummary(entry.Attachments[i]), cpAccent, True, -1);
          end
          else
            AddLine(AttachmentSummary(entry.Attachments[i]), cpAccent, True, -1);
          detail := Trim(entry.Attachments[i].Genre);
          if entry.Attachments[i].Src <> '' then
            detail := Trim(detail + '   ' + entry.Attachments[i].Src);
          if detail <> '' then
            AddLine('   ' + detail, cpMeta, False, -1);
        end;
    end;

    if Length(images) > 0 then
    begin
      AddLine('', cpText, False, -2);
      AddLine('🖼 ' + IntToStr(Length(images)) +
        ' image(s) in this thread — press i to view', cpMeta, False, -2);
    end;

    AddLine('', cpText, False, -2);
    AddLine(HLine(textW), cpMeta, False, -2);
    if Length(replies) = 1 then
      AddLine('1 reply', cpMeta, False, -2)
    else
      AddLine(IntToStr(Length(replies)) + ' replies', cpMeta, False, -2);
    AddLine('', cpText, False, -2);

    // Replies (oldest first). One level of indent for nested replies.
    for i := 0 to High(replies) do
    begin
      if replies[i].ParentReplyId <> '' then
        indent := '  '
      else
        indent := '';
      head := '@' + replies[i].AuthorUsername + '   ·   ' +
        RelativeTime(replies[i].CreatedAt) + EditedTag(replies[i].EditedAt);
      AddLine(indent + head, cpAccent, False, i);
      if replies[i].Deleted then
        AddLine(indent + '[deleted]', cpMeta, False, i)
      else
        AddMarkdown(CleanImageMarkdown(replies[i].Content), indent, i, textW);
      AddLine('', cpText, False, i);
    end;

    if cursor <> '' then
      AddLine('— press m to load more replies —', cpMeta, False, -2);
  end;

  function FirstLineOf(owner: Integer): Integer;
  var
    i: Integer;
  begin
    Result := -1;
    for i := 0 to High(lineOwner) do
      if lineOwner[i] = owner then
        Exit(i);
  end;

  function LastLineOf(owner: Integer): Integer;
  var
    i: Integer;
  begin
    Result := -1;
    for i := 0 to High(lineOwner) do
      if lineOwner[i] = owner then
        Result := i;
  end;

  procedure ScrollToSel;
  var
    s, e2: Integer;
  begin
    s := FirstLineOf(selReply);
    if s < 0 then
      Exit;
    e2 := LastLineOf(selReply);
    if s < top then
      top := s
    else if e2 >= top + visible then
      top := s;
    if top > MaxTop then
      top := MaxTop;
    if top < 0 then
      top := 0;
  end;

  { Toggle watching this thread. The header/status flip is the success feedback;
    only failures and rate-limit blocks surface a (red) message. }
  procedure DoWatchToggle;
  var
    lerr, terr: string;
  begin
    if not Limiter.Check('watch', lerr) then
    begin
      Fail(lerr);
      Exit;
    end;
    if watching then
    begin
      if UnwatchThread(sess, entry.PostId, terr) then
      begin
        Limiter.Note('watch');
        watching := False;
      end
      else
        Fail('Unwatch failed: ' + terr);
    end
    else if WatchThread(sess, entry.PostId, terr) then
    begin
      Limiter.Note('watch');
      watching := True;
    end
    else
      Fail('Watch failed: ' + terr);
  end;

  { Report the selected item (entry or reply) to moderators, with an optional
    reason. Can't report your own content. }
  procedure DoFlag;
  var
    reason, lerr, kind, id: string;
    already, ok: Boolean;
  begin
    if SelAuthor = sess.Username then
    begin
      Fail('You can''t report your own content.');
      Exit;
    end;
    if selReply = -1 then
    begin
      kind := 'entry';
      id := entry.PostId;
    end
    else
    begin
      kind := 'reply';
      id := replies[selReply].ReplyId;
    end;
    if not UIConfirm('Report this ' + kind + ' to moderators?') then
      Exit;
    reason := '';
    if UIConfirm('Add a reason?') then
      if not UIPromptLine('Reason (Esc to skip):', reason) then
        reason := '';
    if not Limiter.Check('flag', lerr) then
    begin
      Fail(lerr);
      Exit;
    end;
    if selReply = -1 then
      ok := FlagEntry(sess, id, reason, already, lerr)
    else
      ok := FlagReply(sess, id, reason, already, lerr);
    if ok then
    begin
      Limiter.Note('flag');
      if already then
        Info('Already reported.')
      else
        Info('Reported. ✓');
    end
    else
      Fail('Report failed: ' + lerr);
  end;

  { The n-th (1-based) playable audio attachment, images skipped. }
  function AudioAt(n: Integer; out url, lbl: string): Boolean;
  var
    i, c: Integer;
  begin
    Result := False;
    c := 0;
    for i := 0 to High(entry.Attachments) do
      if (LowerCase(entry.Attachments[i].Kind) = 'audio') and
         (entry.Attachments[i].Src <> '') then
      begin
        Inc(c);
        if c = n then
        begin
          url := entry.Attachments[i].Src;
          lbl := AttachmentSummary(entry.Attachments[i]);
          Exit(True);
        end;
      end;
  end;

  function AudioCount: Integer;
  var
    i: Integer;
  begin
    Result := 0;
    for i := 0 to High(entry.Attachments) do
      if (LowerCase(entry.Attachments[i].Kind) = 'audio') and
         (entry.Attachments[i].Src <> '') then
        Inc(Result);
  end;

  { Play the n-th audio track in the background, replacing any current one. }
  procedure PlayTrack(n: Integer);
  var
    url, lbl: string;
  begin
    if Gated then
    begin
      Info('Reveal content first (x).');
      Exit;
    end;
    if not AudioAt(n, url, lbl) then
      Exit; // out of range: ignore
    if PlayAudio(url, lbl) then
      Info('Playing ▶ ' + lbl)
    else
      Fail('Could not start mpv (need mpv + yt-dlp on PATH).');
  end;

  { Open the selected item's first link in the browser. }
  procedure DoOpenLink;
  var
    u: string;
  begin
    u := FirstUrl(SelContent);
    if u = '' then
      Info('No link to open here.')
    else if OpenUrl(u) then
      Info('Opening ' + u)
    else
      Fail('Could not open link (need xdg-open on PATH).');
  end;

  { The `o` key: stop if playing, else play the first track, else — when the
    item has no audio — open its first link. }
  procedure DoOpen;
  begin
    if IsPlaying then
    begin
      StopAudio;
      Info('Stopped.');
    end
    else if Gated then
      Info('Reveal content first (x).') // don't expose attachments/links while gated
    else if AudioCount >= 1 then
      PlayTrack(1)
    else
      DoOpenLink;
  end;

  { Edit the body of the selected item (your own entry/reply). The 5-minute
    window and supporter requirement are server-enforced; a 403 surfaces here. }
  procedure DoEdit;
  var
    derr: string;
    fresh: TEntry;
  begin
    if SelAuthor <> sess.Username then
    begin
      Fail('You can only edit your own content.');
      Exit;
    end;
    if selReply = -1 then
    begin
      if entry.Deleted then
      begin
        Fail('This entry was deleted.');
        Exit;
      end;
      if EditEntryContent(sess, entry.PostId, entry.Content, entry.ContentWarning) then
      begin
        // refetch so the new body + "· edited" marker show; keep old on failure
        if FetchEntryById(sess, entry.PostId, fresh, derr) then
          entry := fresh;
        BuildLines;
        Info('Edited. ✓');
      end;
    end
    else
    begin
      if replies[selReply].Deleted then
      begin
        Fail('This reply was deleted.');
        Exit;
      end;
      if EditReplyContent(sess, replies[selReply].ReplyId, replies[selReply].Content) then
      begin
        LoadReplies(True); // refetch replies -> edited content + marker
        BuildLines;
        Info('Edited. ✓');
      end;
    end;
  end;

  procedure Redraw;
  var
    i, idx: Integer;
    status, selDesc, wtag, hsum: string;
  begin
    visible := ScreenRows - 2;
    if visible < 1 then
      visible := 1;
    if selReply < -1 then
      selReply := -1;
    if selReply > High(replies) then
      selReply := High(replies);
    if top > MaxTop then
      top := MaxTop;
    if top < 0 then
      top := 0;

    UIErase;
    if watching then
      wtag := ' 👁 watching'
    else
      wtag := '';
    if Gated then
      if Trim(entry.ContentWarning) <> '' then
        hsum := 'CW: ' + entry.ContentWarning
      else
        hsum := '[NSFW hidden]'
    else
      hsum := EntrySummary(entry);
    DrawBar(0, cpHeader, ' thread' + wtag + '   ·   @' + entry.AuthorUsername +
      '   ·   ' + hsum);

    for i := 0 to visible - 1 do
    begin
      idx := top + i;
      if idx <= High(lines) then
      begin
        if lineOwner[idx] = selReply then
          DrawText(1 + i, 0, cpAccent, '▎', True);
        DrawRuns(1 + i, 1, lines[idx]);
      end;
    end;

    if err <> '' then
      if errOk then
        DrawBar(ScreenRows - 1, cpAccent, ' ' + err + '    (q back)')
      else
        DrawBar(ScreenRows - 1, cpError, ' ' + err + '    (q back)')
    else
    begin
      if selReply = -1 then
        selDesc := 'entry'
      else
        selDesc := 'reply @' + replies[selReply].AuthorUsername;
      status := ' ' + selDesc + '   ·   ↑↓/Space scroll · j/k select · ';
      if entry.RepliesDisabled then
        status := status + 'replies off'
      else
        status := status + 'c reply';
      status := status + ' · b bookmark · p profile';
      if entry.HasEvent then
        if attending then
          status := status + ' · a leave event'
        else
          status := status + ' · a attend';
      if watching then
        status := status + ' · w unwatch'
      else
        status := status + ' · w watch';
      if Gateable then
        if revealed then
          status := status + ' · x hide'
        else
          status := status + ' · x reveal';
      if SelAuthor = sess.Username then
        status := status + ' · e edit · d delete'
      else
        status := status + ' · f flag';
      if Length(images) > 0 then
        status := status + ' · i img';
      if AudioCount >= 1 then
        if IsPlaying then
          status := status + ' · o stop'
        else if AudioCount = 1 then
          status := status + ' · o play'
        else
        begin
          if AudioCount > 9 then
            i := 9
          else
            i := AudioCount;
          status := status + ' · 1-' + IntToStr(i) + ' play';
        end
      else if FirstUrl(SelContent) <> '' then
        status := status + ' · o open';
      if cursor <> '' then
        status := status + ' · m more';
      status := status + ' · q back';
      DrawBar(ScreenRows - 1, cpStatus, status);
    end;
    UIRefresh;
  end;

begin
  Result := False;
  err := '';
  errOk := False;
  selReply := -1;
  revealed := False;
  attendKnown := False;
  attending := False;
  attendOpen := False;
  attendCount := 0;
  LoadAttend;
  LoadReplies(True);
  BuildLines;
  top := 0;
  lastCols := ScreenCols;
  FetchWatchStatus(sess, entry.PostId, watching, derr); // derr ignored: defaults to not-watching
  repeat
    if ScreenCols <> lastCols then
    begin
      BuildLines;
      lastCols := ScreenCols;
    end;
    Redraw;
    key := UIGetKey;
    case key of
      Ord('q'), 27, Ord('h'), KEY_LEFT, KEY_BACKSPACE, 127:
        Break;
      Ord('j'): // select next entry/reply
        begin
          if selReply < High(replies) then
            Inc(selReply);
          ScrollToSel;
        end;
      Ord('k'): // select previous
        begin
          if selReply > -1 then
            Dec(selReply);
          ScrollToSel;
        end;
      KEY_DOWN: // scroll one line (Redraw clamps top)
        Inc(top);
      KEY_UP:
        top := top - 1;
      KEY_NPAGE, Ord(' '): // Space is the discoverable "read more" key
        top := top + visible;
      KEY_PPAGE:
        top := top - visible;
      Ord('g'):
        begin
          selReply := -1;
          top := 0;
        end;
      Ord('G'):
        begin
          selReply := High(replies);
          ScrollToSel;
        end;
      Ord('m'):
        if cursor <> '' then
        begin
          LoadReplies(False);
          BuildLines;
        end;
      Ord('i'):
        if Gated then
          Info('Reveal content first (x).')
        else if Length(images) > 0 then
          ViewImages(images)
        else
          Info('No images in this thread.');
      Ord('p'):
        RunProfile(sess, SelAuthor);
      Ord('b'):
        if not Limiter.Check('bookmark', derr) then
          Fail(derr)
        else if CreateBookmarkPost(sess, entry.PostId, bmid, derr) then
        begin
          Limiter.Note('bookmark');
          Info('Bookmarked this post.');
        end
        else
          Fail('Bookmark failed: ' + derr);
      Ord('w'):
        DoWatchToggle;
      Ord('a'):
        DoAttendToggle;
      Ord('f'):
        DoFlag;
      Ord('o'):
        DoOpen;
      Ord('e'):
        DoEdit;
      Ord('1')..Ord('9'):
        PlayTrack(key - Ord('0'));
      Ord('x'):
        if Gateable then
        begin
          revealed := not revealed;
          BuildLines; // re-render body/images with the new gate state
        end;
      Ord('c'):
        if entry.RepliesDisabled then
          Info('Replies are disabled on this entry.')
        else
        begin
          if selReply = -1 then
          begin
            if ComposeReply(sess, entry.PostId, ListSummary(entry)) then
              Result := True;
          end
          else if ComposeReplyTo(sess, entry.PostId, replies[selReply].ReplyId,
            '@' + replies[selReply].AuthorUsername) then
            Result := True;
          if Result then
          begin
            LoadReplies(True);
            BuildLines;
            selReply := High(replies); // select the newest reply
            ScrollToSel;
          end;
          err := '';
        end;
      Ord('d'):
        if selReply = -1 then
        begin
          if entry.AuthorUsername <> sess.Username then
            Fail('You can only delete your own entries.')
          else if UIConfirm('Delete your entry? This cannot be undone.') then
          begin
            if DeleteEntry(sess, entry.PostId, derr) then
            begin
              Result := True;
              Break;
            end
            else
              Fail('Delete failed: ' + derr);
          end;
        end
        else if replies[selReply].AuthorUsername <> sess.Username then
          Fail('You can only delete your own replies.')
        else if UIConfirm('Delete your reply? This cannot be undone.') then
        begin
          if DeleteReply(sess, replies[selReply].ReplyId, derr) then
          begin
            Result := True;
            LoadReplies(True);
            BuildLines;
            if selReply > High(replies) then
              selReply := High(replies);
            ScrollToSel;
          end
          else
            Fail('Delete failed: ' + derr);
        end;
      Ord('r'):
        begin
          err := '';
          LoadReplies(True);
          BuildLines;
          selReply := -1;
          top := 0;
        end;
    end;
  until False;
end;

end.
