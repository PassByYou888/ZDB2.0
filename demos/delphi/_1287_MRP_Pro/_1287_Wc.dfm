object Wc_Form: TWc_Form
  Left = 0
  Top = 0
  Caption = #24037#20316#20013#24515
  ClientHeight = 560
  ClientWidth = 880
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 880
    Height = 64
    Align = alTop
    BevelOuter = bvNone
    Color = clWhite
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 16
      Top = 8
      Width = 140
      Height = 28
      Caption = #24037#20316#20013#24515
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -20
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblHint: TLabel
      Left = 16
      Top = 40
      Width = 840
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#32500#25252#36710#38388' / '#20135#32447' / '#26426#21488#21450#20854#23567#26102#36153#29575#12290#36153#29575#26159#25253#24037#25240#31639#20154#24037#25104#26412#30340#21807#19968#20381#25454#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 530
    Width = 880
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 880
      Height = 30
      Align = alClient
      AlignWithMargins = True
      Margins.Left = 12
      Margins.Top = 5
      Margins.Right = 12
      Margins.Bottom = 5
      AutoSize = False
      Caption = #23601#32490
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
  end
  object pnlList: TPanel
    Left = 0
    Top = 64
    Width = 500
    Height = 466
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 2
    object sgList: TStringGrid
      Left = 12
      Top = 12
      Width = 476
      Height = 442
      Align = alClient
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgListSelectCell
      ColWidths = (
        80
        130
        110
        70
        70
        50)
    end
  end
  object pnlEdit: TPanel
    Left = 500
    Top = 64
    Width = 380
    Height = 466
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblCode: TLabel
      Left = 12
      Top = 1
      Width = 70
      Height = 17
      Caption = #32534#30721
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblName: TLabel
      Left = 12
      Top = 51
      Width = 70
      Height = 17
      Caption = #21517#31216
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblDept: TLabel
      Left = 12
      Top = 101
      Width = 70
      Height = 17
      Caption = #25152#23646#37096#38376
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblCap: TLabel
      Left = 12
      Top = 151
      Width = 70
      Height = 17
      Caption = #26085#20135#33021
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblRate: TLabel
      Left = 12
      Top = 201
      Width = 70
      Height = 17
      Caption = #23567#26102#36153#29575
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object edCode: TEdit
      Left = 12
      Top = 22
      Width = 330
      Height = 25
      TabOrder = 0
    end
    object edName: TEdit
      Left = 12
      Top = 72
      Width = 330
      Height = 25
      TabOrder = 1
    end
    object edDept: TEdit
      Left = 12
      Top = 122
      Width = 330
      Height = 25
      TabOrder = 2
    end
    object edCap: TEdit
      Left = 12
      Top = 172
      Width = 330
      Height = 25
      TabOrder = 3
    end
    object edRate: TEdit
      Left = 12
      Top = 222
      Width = 330
      Height = 25
      TabOrder = 4
    end
    object chkEnabled: TCheckBox
      Left = 12
      Top = 272
      Width = 120
      Height = 20
      Caption = #21551#29992
      TabOrder = 5
    end
    object btnNew: TButton
      Left = 12
      Top = 306
      Width = 100
      Height = 34
      Caption = #26032#22686
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 6
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 122
      Top = 306
      Width = 100
      Height = 34
      Caption = #20445#23384
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 7
      OnClick = btnSaveClick
    end
    object btnToggle: TButton
      Left = 232
      Top = 306
      Width = 110
      Height = 34
      Caption = #20572#29992' / '#21551#29992
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 8
      OnClick = btnToggleClick
    end
  end
end
