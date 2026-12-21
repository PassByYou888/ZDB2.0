unit _1286_Ask;

{ A yes/no question in Chinese.

  The original asked through Z.Busy's Ask_CN, which builds its dialog in code and
  cannot be compiled on FPC (Z.Busy needs a TProc that FPC rejects). Rather than
  fall back to MessageDlg, whose buttons come from LCL's language files and would
  read "Yes / No" next to Chinese text, the question is a designed window of its
  own: the layout lives in _1286_Ask.lfm where a human can edit it. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Graphics, Controls, Forms, StdCtrls, ExtCtrls;

type
  TAsk_Form = class(TForm)
    pnlBody: TPanel;
    lblText: TLabel;
    btnYes: TButton;
    btnNo: TButton;
    procedure FormCreate(Sender: TObject);
    procedure btnYesClick(Sender: TObject);
    procedure btnNoClick(Sender: TObject);
  public
    { Turns the same window into a one-button notice: the caller wanted to say
      something, not to ask. }
    procedure Make_Notice;
  end;

{ Shows the question and blocks until the user answers. Returns True for the
  affirmative button. A nil owner still works: the dialog is centred on screen. }
function Ask_CN(AOwner: TCustomForm; const Text_: string): Boolean;

{ Shows one sentence with a single 确定 button. Used where Z.Busy's Say_CN was:
  a failure the user has to read before carrying on. }
procedure Say_CN(AOwner: TCustomForm; const Text_: string);

implementation

{$R *.lfm}

function Ask_CN(AOwner: TCustomForm; const Text_: string): Boolean;
var
  F: TAsk_Form;
begin
  { Create, not CreateNew: the layout comes from the .lfm resource, and CreateNew
    would leave every control nil. }
  F := TAsk_Form.Create(AOwner);
  try
    F.lblText.Caption := Text_;
    Result := F.ShowModal = mrYes;
  finally
    F.Free;
  end;
end;

procedure Say_CN(AOwner: TCustomForm; const Text_: string);
var
  F: TAsk_Form;
begin
  F := TAsk_Form.Create(AOwner);
  try
    F.lblText.Caption := Text_;
    F.Make_Notice;
    F.ShowModal;
  finally
    F.Free;
  end;
end;

procedure TAsk_Form.Make_Notice;
begin
  btnYes.Caption := '确定';
  { The 取消 button is removed rather than disabled: a greyed button in a notice
    reads as an error of its own. The remaining one is placed where the pair was
    centred, so the dialog still looks balanced. }
  btnNo.Visible := False;
  btnYes.Left := (ClientWidth - btnYes.Width) div 2;
  btnNo.Cancel := False;
end;

procedure TAsk_Form.FormCreate(Sender: TObject);
begin
  btnNo.ModalResult := mrNo;
  btnYes.ModalResult := mrYes;
  btnYes.Default := True;
  btnNo.Cancel := True;
end;

procedure TAsk_Form.btnYesClick(Sender: TObject);
begin
  ModalResult := mrYes;
end;

procedure TAsk_Form.btnNoClick(Sender: TObject);
begin
  ModalResult := mrNo;
end;

end.
