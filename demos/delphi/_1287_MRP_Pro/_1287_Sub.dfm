object Sub_Form: TSub_Form
  Left = 0
  Top = 0
  Caption = #22996#22806#21152#24037
  ClientHeight = 700
  ClientWidth = 1280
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
    Width = 1280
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
      Caption = #22996#22806#21152#24037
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
      Width = 1240
      Height = 18
      AutoSize = False
      Caption = #29992#36884#65306#25226#24037#24207#22806#21457#32473#20379#24212#21830#12290#20808#24314#33609#31295#65288#31995#32479#25353' BOM '#20923#32467#29992#26009#65289#65292#21457#26009#26102#21407#26009#20174' RM '#20986#21040#22806#21327#22312#36884' SUB'#65292#25910#22238#26102#25353#29992#26009#21152#21152#24037#36153#31639#20986#25104#21697#21333#20301#25104#26412#24182#20837' FG'#12290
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
    Top = 670
    Width = 1280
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
      Width = 1280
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
    Top = 64
    Width = 760
    Height = 606
    Align = alLeft
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 2
    object sgOrders: TStringGrid
      Left = 12
      Top = 12
      Width = 736
      Height = 268
      Align = alTop
      ColCount = 10
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnSelectCell = sgOrdersSelectCell
      ColWidths = (
        104
        92
        126
        50
        46
        46
        58
        64
        52
        66)
    end
    object lblComp: TLabel
      Left = 12
      Top = 280
      Width = 736
      Height = 26
      Align = alTop
      AutoSize = False
      Caption = '  '#36873#20013#22806#21327#21333#30340#29992#26009#26126#32454#65288#21457#26009#25353#36825#24352#28165#21333#19968#27425#20986#24211#65292#25104#26412#25353#24403#26102#20179#24211#22343#20215#20923#32467#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
    object sgComp: TStringGrid
      Left = 12
      Top = 306
      Width = 736
      Height = 288
      Align = alClient
      ColCount = 4
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 2
      ColWidths = (
        240
        60
        70
        76)
    end
  end
  object pnlEdit: TPanel
    Left = 760
    Top = 64
    Width = 520
    Height = 606
    Align = alClient
    BevelOuter = bvNone
    BorderWidth = 12
    TabOrder = 3
    object lblVendor: TLabel
      Left = 12
      Top = 1
      Width = 120
      Height = 17
      Caption = #22806#21327#21378#21830
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMat: TLabel
      Left = 12
      Top = 51
      Width = 120
      Height = 17
      Caption = #22806#21327#29289#26009
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblQty: TLabel
      Left = 12
      Top = 101
      Width = 120
      Height = 17
      Caption = #22806#21327#25968#37327
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblFee: TLabel
      Left = 12
      Top = 151
      Width = 140
      Height = 17
      Caption = #21152#24037#36153#65288#25972#21333#37329#39069#65289
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblDue: TLabel
      Left = 12
      Top = 201
      Width = 120
      Height = 17
      Caption = #20132#26399
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblRecv: TLabel
      Left = 12
      Top = 251
      Width = 140
      Height = 17
      Caption = #26412#27425#25910#22238#25968#37327
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object lblMemo: TLabel
      Left = 12
      Top = 301
      Width = 120
      Height = 17
      Caption = #22791#27880
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object edVendor: TEdit
      Left = 12
      Top = 22
      Width = 470
      Height = 25
      TabOrder = 0
    end
    object cbMat: TComboBox
      Left = 12
      Top = 72
      Width = 470
      Height = 25
      Style = csDropDownList
      TabOrder = 1
    end
    object edQty: TEdit
      Left = 12
      Top = 122
      Width = 470
      Height = 25
      TabOrder = 2
    end
    object edFee: TEdit
      Left = 12
      Top = 172
      Width = 470
      Height = 25
      TabOrder = 3
    end
    object edDue: TEdit
      Left = 12
      Top = 222
      Width = 470
      Height = 25
      TabOrder = 4
    end
    object edRecv: TEdit
      Left = 12
      Top = 272
      Width = 470
      Height = 25
      TabOrder = 5
    end
    object edMemo: TEdit
      Left = 12
      Top = 322
      Width = 470
      Height = 25
      TabOrder = 6
    end
    object lblInfo: TLabel
      Left = 12
      Top = 356
      Width = 470
      Height = 36
      AutoSize = False
      Caption = #29992#26009#25104#26412#19982#21333#20301#25104#26412
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      WordWrap = True
    end
    object btnNew: TButton
      Left = 12
      Top = 396
      Width = 110
      Height = 34
      Caption = #26032#24314#33609#31295
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 7
      OnClick = btnNewClick
    end
    object btnSave: TButton
      Left = 132
      Top = 396
      Width = 110
      Height = 34
      Caption = #20445#23384#33609#31295
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 8
      OnClick = btnSaveClick
    end
    object btnSend: TButton
      Left = 252
      Top = 396
      Width = 110
      Height = 34
      Caption = #21457#26009#20986#24211
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 9
      OnClick = btnSendClick
    end
    object btnRecv: TButton
      Left = 12
      Top = 438
      Width = 110
      Height = 34
      Caption = #25910#22238#20837#24211
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 10
      OnClick = btnRecvClick
    end
    object btnClose: TButton
      Left = 132
      Top = 438
      Width = 110
      Height = 34
      Caption = #20851#21333
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 11
      OnClick = btnCloseClick
    end
    object btnReload: TButton
      Left = 252
      Top = 438
      Width = 110
      Height = 34
      Caption = #21047#26032
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -13
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 12
      OnClick = btnReloadClick
    end
  end
end
