object Route_Form: TRoute_Form
  Left = 0
  Top = 0
  Caption = #24037#33402#36335#32447
  ClientHeight = 640
  ClientWidth = 1100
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
    Width = 1100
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
      Caption = #24037#33402#36335#32447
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
      Width = 1060
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#32500#25252#20135#21697#30340#21152#24037#24037#24207#19982#24037#26102#12290#24038#26639#28857#36873#19968#26465#24037#33402#65292#21491#19979#34920#26684#22635#24037#24207#21495#12289#21517#31216#12289#24037#20316#20013#24515#19982#24037#26102#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
  end
  object pnlHead: TPanel
    Left = 0
    Top = 64
    Width = 1100
    Height = 76
    Align = alTop
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblMat: TLabel
      Left = 12
      Top = 3
      Width = 40
      Height = 17
      Caption = #29289#26009
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblVer: TLabel
      Left = 274
      Top = 3
      Width = 40
      Height = 17
      Caption = #29256#26412
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblNote: TLabel
      Left = 12
      Top = 54
      Width = 560
      Height = 17
      Caption = #25552#31034#65306#24037#24207#21495#24314#35758' 10'#12289'20'#12289'30 '#36882#22686#65307#20934#22791#24037#26102#25353#21333#35745#65292#21333#20214#24037#26102#25353#20214#35745#12290
      Font.Charset = GB2312_CHARSET
      Font.Color = 8421504
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object cbMat: TComboBox
      Left = 12
      Top = 24
      Width = 250
      Height = 25
      Style = csDropDownList
      TabOrder = 0
    end
    object edVer: TEdit
      Left = 274
      Top = 24
      Width = 56
      Height = 25
      TabOrder = 1
    end
    object chkEnabled: TCheckBox
      Left = 348
      Top = 28
      Width = 60
      Height = 20
      Caption = #21551#29992
      TabOrder = 2
    end
    object btnNew: TButton
      Left = 760
      Top = 20
      Width = 100
      Height = 32
      Caption = #26032#24314#24037#33402
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 3
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 868
      Top = 20
      Width = 100
      Height = 32
      Caption = #20445#23384#24037#33402
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 4
      OnClick = btnSaveClick
    end
    object btnCalc: TButton
      Left = 976
      Top = 20
      Width = 104
      Height = 32
      Caption = #24037#26102#39044#35272
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      TabOrder = 5
      OnClick = btnCalcClick
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 610
    Width = 1100
    Height = 30
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblStatus: TLabel
      Left = 0
      Top = 0
      Width = 1100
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
  object pnlLeft: TPanel
    Left = 0
    Top = 140
    Width = 340
    Height = 470
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblListCap: TLabel
      Left = 12
      Top = 12
      Width = 316
      Height = 22
      Align = alTop
      Caption = #24050#26377#24037#33402
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgList: TStringGrid
      Left = 12
      Top = 34
      Width = 316
      Height = 424
      Align = alClient
      ColCount = 4
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgListSelectCell
      ColWidths = (
        150
        44
        60
        46)
    end
  end
  object pnlOps: TPanel
    Left = 340
    Top = 140
    Width = 760
    Height = 470
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 4
    object lblOpsCap: TLabel
      Left = 12
      Top = 12
      Width = 736
      Height = 22
      Align = alTop
      Caption = #24037#24207#26126#32454#65288#21487#30452#25509#32534#36753#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -14
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      Layout = tlCenter
    end
    object sgOps: TStringGrid
      Left = 12
      Top = 34
      Width = 736
      Height = 424
      Align = alClient
      ColCount = 6
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 11
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goEditing]
      TabOrder = 0
      OnSetEditText = sgOpsSetEditText
      ColWidths = (
        70
        180
        120
        110
        110
        60)
    end
  end
end
