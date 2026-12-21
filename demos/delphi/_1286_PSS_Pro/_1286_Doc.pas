unit _1286_Doc;

{ 单据中心. This is where a typed document becomes a fact: approving moves the
  stock, writes the ledger, settles the balance and freezes the cost.

  The three things a document can be
  ----------------------------------
  * a draft (st = 0): typed, no effect, deletable;
  * posted (st = 1): stock and money have moved, deletable never;
  * reversed (rev = 1) with its red twin (red = 1): both remain, both are out of
    the reports, and the shelf is back where it was.

  The window deliberately offers no editing of a posted document. A number that
  has already been reported is corrected by reversing it and writing the right
  document, which leaves a trail a stocktake can be checked against.
}

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Variants, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Grids,
  Z.Core, Z.UnicodeMixedLib,
  _1286_Core, _1286_Ui, Z.Busy;

type
  TDoc_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblKind: TLabel;
    cbKind: TComboBox;
    lblState: TLabel;
    cbState: TComboBox;
    lblFrom: TLabel;
    edFrom: TEdit;
    lblTo: TLabel;
    edTo: TEdit;
    btnRefresh: TButton;
    btnPost: TButton;
    btnReverse: TButton;
    btnDrop: TButton;
    btnClose: TButton;
    pnlBottom: TPanel;
    lblLines: TLabel;
    sgLines: TStringGrid;
    sgDocs: TStringGrid;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnPostClick(Sender: TObject);
    procedure btnReverseClick(Sender: TObject);
    procedure btnDropClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure sgDocsSelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    FDoc_Ids: array of Int64;
    procedure Refresh_Docs;
    function Selected_Doc: Int64;
    procedure Refresh_Lines(Doc_Id: Int64);
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Docs(const Dir_: string);

implementation

{$R *.dfm}

procedure Show_Docs(const Dir_: string);
var
  F: TDoc_Form;
begin
  F := TDoc_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TDoc_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

function Kind_Caption(const Kind_: string): string;
begin
  if Kind_ = DK_In then
      Result := '采购入库'
  else if Kind_ = DK_Out then
      Result := '销售出库'
  else if Kind_ = DK_Move then
      Result := '仓库调拨'
  else if Kind_ = DK_Adjust then
      Result := '库存盘点'
  else
      Result := Kind_;
end;

procedure TDoc_Form.FormCreate(Sender: TObject);
begin
  sgDocs.Cells[0, 0] := '单号';
  sgDocs.Cells[1, 0] := '类型';
  sgDocs.Cells[2, 0] := '仓库';
  sgDocs.Cells[3, 0] := '往来单位';
  sgDocs.Cells[4, 0] := '日期';
  sgDocs.Cells[5, 0] := '金额';
  sgDocs.Cells[6, 0] := '状态';
  sgDocs.Cells[7, 0] := '备注';

  sgLines.Cells[0, 0] := '编码';
  sgLines.Cells[1, 0] := '名称';
  sgLines.Cells[2, 0] := '数量';
  sgLines.Cells[3, 0] := '单价';
  sgLines.Cells[4, 0] := '金额';
  sgLines.Cells[5, 0] := '单位成本';

  cbKind.Items.Clear;
  cbKind.Items.Add('全部类型');
  cbKind.Items.Add('采购入库');
  cbKind.Items.Add('销售出库');
  cbKind.Items.Add('仓库调拨');
  cbKind.Items.Add('库存盘点');
  cbKind.ItemIndex := 0;

  cbState.Items.Clear;
  cbState.Items.Add('全部状态');
  cbState.Items.Add('仅草稿');
  cbState.Items.Add('仅已过账');
  cbState.Items.Add('仅已冲红');
  cbState.Items.Add('仅红字单');
  cbState.ItemIndex := 0;
  { Both grids sit in splitters, so their widths change twice over when the frame
    is dragged; the weights are re-applied on every resize. }
  Fit_Forms_On_Resize(Self);
end;

procedure TDoc_Form.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
end;

procedure TDoc_Form.FormShow(Sender: TObject);
begin
  Refresh_Docs;
end;

procedure TDoc_Form.Refresh_Docs;
var
  B: TBook;
  err, want_kind, w1: string;
  i, r, wi: Integer;
  st: Integer;
  amount: Double;
  shown: Integer;
begin
  Busy_Start(Self, '正在读取账套并重算列表…');
  try
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;

  case cbKind.ItemIndex of
    1: want_kind := DK_In;
    2: want_kind := DK_Out;
    3: want_kind := DK_Move;
    4: want_kind := DK_Adjust;
  else
    want_kind := '';
  end;

  SetLength(FDoc_Ids, 0);
  r := 1;
  sgDocs.RowCount := 2;
  amount := 0;
  shown := 0;

  { Newest first: the document a clerk wants to check is almost always the one
    just written. }
  for i := Length(B.Docs) - 1 downto 0 do
    begin
      if (want_kind <> '') and (B.Docs[i].Kind_ <> want_kind) then
          Continue;
      if (Trim(edFrom.Text) <> '') and (B.Docs[i].Day < Trim(edFrom.Text)) then
          Continue;
      if (Trim(edTo.Text) <> '') and (B.Docs[i].Day > Trim(edTo.Text)) then
          Continue;
      case cbState.ItemIndex of
        1: if B.Docs[i].St <> ST_Draft then Continue;
        2: if B.Docs[i].St <> ST_Posted then Continue;
        3: if B.Docs[i].Rev <> 1 then Continue;
        4: if B.Docs[i].Red <> 1 then Continue;
      end;

      SetLength(FDoc_Ids, r);
      FDoc_Ids[r - 1] := B.Docs[i].Id;

      w1 := '';
      wi := Find_Wh(B, B.Docs[i].Wh_Id);
      if wi >= 0 then
          w1 := B.Whs[wi].Name_;
      if B.Docs[i].Kind_ = DK_Move then
        begin
          wi := Find_Wh(B, B.Docs[i].To_Wh_Id);
          if wi >= 0 then
              w1 := w1 + ' → ' + B.Whs[wi].Name_;
        end;

      sgDocs.Cells[0, r] := B.Docs[i].No_;
      sgDocs.Cells[1, r] := Kind_Caption(B.Docs[i].Kind_);
      sgDocs.Cells[2, r] := w1;
      sgDocs.Cells[3, r] := B.Docs[i].Partner;
      sgDocs.Cells[4, r] := B.Docs[i].Day;
      sgDocs.Cells[5, r] := Num2(B.Docs[i].Amount);
      st := B.Docs[i].St;
      if B.Docs[i].Red = 1 then
          sgDocs.Cells[6, r] := '红字'
      else if B.Docs[i].Rev = 1 then
          sgDocs.Cells[6, r] := '已冲红'
      else if st = ST_Posted then
          sgDocs.Cells[6, r] := '已过账'
      else
          sgDocs.Cells[6, r] := '草稿';
      sgDocs.Cells[7, r] := B.Docs[i].Note_;
      if st = ST_Posted then
          amount := amount + B.Docs[i].Amount;
      Inc(shown);
      Inc(r);
      sgDocs.RowCount := r + 1;
    end;

  Say(Format('共 %d 张单据，已过账金额合计 %s 元（红字与冲红按原样列出）',
    [shown, Money(amount)]));
  if shown > 0 then
      Refresh_Lines(FDoc_Ids[0])
  else
      Refresh_Lines(0);
  finally
    Busy_Stop;
  end;
end;

function TDoc_Form.Selected_Doc: Int64;
begin
  Result := 0;
  if (sgDocs.Row >= 1) and (sgDocs.Row - 1 <= High(FDoc_Ids)) then
      Result := FDoc_Ids[sgDocs.Row - 1];
end;

procedure TDoc_Form.Refresh_Lines(Doc_Id: Int64);
var
  B: TBook;
  err: string;
  i, r, ii: Integer;
begin
  sgLines.RowCount := 2;
  for i := 0 to 5 do
      sgLines.Cells[i, 1] := '';
  if Doc_Id = 0 then
      exit;
  if not Load_Book(FDir, B, err) then
      exit;
  r := 1;
  for i := 0 to Length(B.Lines) - 1 do
    if B.Lines[i].Doc_Id = Doc_Id then
      begin
        ii := Find_Item(B, B.Lines[i].Item_Id);
        if ii >= 0 then
          begin
            sgLines.Cells[0, r] := B.Items[ii].Code;
            sgLines.Cells[1, r] := B.Items[ii].Name_;
          end
        else
          begin
            sgLines.Cells[0, r] := '';
            sgLines.Cells[1, r] := '（商品已删除）';
          end;
        sgLines.Cells[2, r] := Qty_S(B.Lines[i].Qty);
        sgLines.Cells[3, r] := Num2(B.Lines[i].Price);
        sgLines.Cells[4, r] := Num2(B.Lines[i].Amount);
        sgLines.Cells[5, r] := Num2(B.Lines[i].Cost_);
        Inc(r);
        sgLines.RowCount := r + 1;
      end;
end;

procedure TDoc_Form.sgDocsSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FDoc_Ids)) then
      Refresh_Lines(FDoc_Ids[ARow - 1]);
end;

procedure TDoc_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_Docs;
end;

procedure TDoc_Form.btnPostClick(Sender: TObject);
var
  id: Int64;
  err: string;
  ok_w: Boolean;
begin
  id := Selected_Doc;
  if id = 0 then
    begin
      Say('先在右边选一张单据。', True);
      exit;
    end;
  { Posting from the centre is the same heaviest write as posting from the
    bill desk, so it gets the same gate and the same wording. }
  Busy_Start(Self, '正在过账…');
  try
    ok_w := Post_Doc(FDir, id, err);
  finally
    Busy_Stop;
  end;
  if not ok_w then
    begin
      Say('过账失败：' + err, True);
      exit;
    end;
  Say('已过账：库存、台账、往来余额都已更新。');
  Refresh_Docs;
end;

procedure TDoc_Form.btnReverseClick(Sender: TObject);
var
  id: Int64;
  err, no: string;
  ok_w: Boolean;
begin
  id := Selected_Doc;
  if id = 0 then
    begin
      Say('先在右边选一张单据。', True);
      exit;
    end;
  { A reversal writes a second document and posts it, so it costs about two
    postings; the panel says so while it runs. }
  Busy_Start(Self, '正在生成红字单并过账…');
  try
    ok_w := Reverse_Doc(FDir, id, no, err);
  finally
    Busy_Stop;
  end;
  if not ok_w then
    begin
      Say('冲红失败：' + err, True);
      exit;
    end;
  Say('已生成红字单 ' + no + ' 并过账，原单标记为已冲红。');
  Refresh_Docs;
end;

procedure TDoc_Form.btnDropClick(Sender: TObject);
var
  id: Int64;
  err: string;
begin
  id := Selected_Doc;
  if id = 0 then
    begin
      Say('先在右边选一张单据。', True);
      exit;
    end;
  if not Drop_Draft(FDir, id, err) then
    begin
      Say('删除失败：' + err, True);
      exit;
    end;
  Say('草稿已删除，库存没有动过。');
  Refresh_Docs;
end;

procedure TDoc_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

end.
