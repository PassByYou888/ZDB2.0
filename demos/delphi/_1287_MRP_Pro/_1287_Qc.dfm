object Qc_Form: TQc_Form
  Left = 0
  Top = 0
  Caption = #36136#37327#26816#39564
  ClientHeight = 640
  ClientWidth = 1200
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
    Width = 1200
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
      Caption = #36136#37327#26816#39564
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
      Width = 1120
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#30331#35760#26469#26009#12289#36807#31243#19982#25104#21697#26816#39564#12290#21491#20391#22635#26816#39564#25968#19982#21512#26684#25968#65292#31995#32479#33258#21160#31639#19981#33391#25968#19982#21512#26684#29575#65307#26816#39564#21333#21482#36861#21152#19981#25913#21160#24211#23384#12290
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
    Top = 610
    Width = 1200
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
      Width = 1200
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
    Width = 780
    Height = 546
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 2
    object sgList: TStringGrid
      Left = 12
      Top = 12
      Width = 756
      Height = 522
      Align = alClient
      ColCount = 10
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgListSelectCell
      ColWidths = (
        126
        56
        96
        104
        60
        54
        50
        56
        62
        72)
    end
  end
  object pnlEdit: TPanel
    Left = 780
    Top = 64
    Width = 420
    Height = 546
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblKind: TLabel
      Left = 12
      Top = 1
      Width = 70
      Height = 17
      Caption = #26816#39564#31867#21035
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblRef: TLabel
      Left = 12
      Top = 51
      Width = 70
      Height = 17
      Caption = #26469#28304#21333#21495
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMat: TLabel
      Left = 12
      Top = 101
      Width = 70
      Height = 17
      Caption = #29289#26009
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblLot: TLabel
      Left = 12
      Top = 151
      Width = 70
      Height = 17
      Caption = #25209#27425#21495
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblChk: TLabel
      Left = 12
      Top = 201
      Width = 70
      Height = 17
      Caption = #26816#39564#25968#37327
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblOk: TLabel
      Left = 12
      Top = 251
      Width = 70
      Height = 17
      Caption = #21512#26684#25968#37327
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblDefect: TLabel
      Left = 12
      Top = 301
      Width = 70
      Height = 17
      Caption = #32570#38519#20195#30721
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblChecker: TLabel
      Left = 12
      Top = 351
      Width = 70
      Height = 17
      Caption = #26816#39564#21592
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMemo: TLabel
      Left = 12
      Top = 401
      Width = 70
      Height = 17
      Caption = #22791#27880
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object cbKind: TComboBox
      Left = 12
      Top = 22
      Width = 360
      Height = 25
      Style = csDropDownList
      TabOrder = 0
    end
    object edRef: TEdit
      Left = 12
      Top = 72
      Width = 360
      Height = 25
      TabOrder = 1
    end
    object cbMat: TComboBox
      Left = 12
      Top = 122
      Width = 360
      Height = 25
      Style = csDropDownList
      TabOrder = 2
    end
    object edLot: TEdit
      Left = 12
      Top = 172
      Width = 360
      Height = 25
      TabOrder = 3
    end
    object edChk: TEdit
      Left = 12
      Top = 222
      Width = 360
      Height = 25
      TabOrder = 4
    end
    object edOk: TEdit
      Left = 12
      Top = 272
      Width = 360
      Height = 25
      TabOrder = 5
    end
    object edDefect: TEdit
      Left = 12
      Top = 322
      Width = 360
      Height = 25
      TabOrder = 6
    end
    object edChecker: TEdit
      Left = 12
      Top = 372
      Width = 360
      Height = 25
      TabOrder = 7
    end
    object edMemo: TEdit
      Left = 12
      Top = 422
      Width = 360
      Height = 25
      TabOrder = 8
    end
    object lblRate: TLabel
      Left = 12
      Top = 456
      Width = 360
      Height = 20
      AutoSize = False
      Caption = #21512#26684#29575#65306#23578#26080#26816#39564#35760#24405
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object btnNew: TButton
      Left = 12
      Top = 486
      Width = 110
      Height = 34
      Caption = #26032#24314#26816#39564#21333
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 9
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 132
      Top = 486
      Width = 110
      Height = 34
      Caption = #20445#23384
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 10
      OnClick = btnSaveClick
    end
  end
end
