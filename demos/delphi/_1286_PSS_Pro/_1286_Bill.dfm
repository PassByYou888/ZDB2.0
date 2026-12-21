object Bill_Form: TBill_Form
  Left = 0
  Top = 0
  Caption = #24405#20837#21488
  ClientHeight = 620
  ClientWidth = 940
  Color = clWhite
  Font.Charset = GB2312_CHARSET
  Font.Color = clWindowText
  Font.Height = -13
  Font.Name = #24494#36719#38597#40657
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnShow = FormShow
  TextHeight = 17
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 940
    Height = 62
    Align = alTop
    BevelOuter = bvNone
    Color = 15921906
    ParentBackground = False
    ParentColor = False
    TabOrder = 0
    object lblTitle: TLabel
      Left = 18
      Top = 10
      Width = 200
      Height = 24
      Caption = #24405#20837#21488
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -19
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblKindHint: TLabel
      Left = 18
      Top = 38
      Width = 600
      Height = 17
      Caption = #35828#26126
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
    Top = 62
    Width = 940
    Height = 86
    Align = alTop
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 1
    object lblWh: TLabel
      Left = 18
      Top = 12
      Width = 60
      Height = 17
      Caption = #20179#24211
    end
    object lblToWh: TLabel
      Left = 192
      Top = 12
      Width = 60
      Height = 17
      Caption = #30446#26631#20179#24211
    end
    object lblPartner: TLabel
      Left = 366
      Top = 12
      Width = 60
      Height = 17
      Caption = #24448#26469#21333#20301
    end
    object lblDay: TLabel
      Left = 580
      Top = 12
      Width = 60
      Height = 17
      Caption = #21333#25454#26085#26399
    end
    object lblNote: TLabel
      Left = 704
      Top = 12
      Width = 60
      Height = 17
      Caption = #22791#27880
    end
    object cbWh: TComboBox
      Left = 18
      Top = 34
      Width = 160
      Height = 25
      Style = csDropDownList
      TabOrder = 0
    end
    object cbToWh: TComboBox
      Left = 192
      Top = 34
      Width = 160
      Height = 25
      Style = csDropDownList
      TabOrder = 1
    end
    object cbPartner: TComboBox
      Left = 366
      Top = 34
      Width = 200
      Height = 25
      Style = csDropDownList
      TabOrder = 2
    end
    object edDay: TEdit
      Left = 580
      Top = 34
      Width = 110
      Height = 25
      TabOrder = 3
      Text = '2026-12-08'
    end
    object edNote: TEdit
      Left = 704
      Top = 34
      Width = 218
      Height = 25
      Anchors = [akLeft, akTop, akRight]
      TabOrder = 4
    end
  end
  object pnlFoot: TPanel
    Left = 0
    Top = 562
    Width = 940
    Height = 58
    Align = alBottom
    BevelOuter = bvNone
    Color = 16448250
    ParentBackground = False
    ParentColor = False
    TabOrder = 2
    object lblTotal: TLabel
      Left = 18
      Top = 20
      Width = 300
      Height = 20
      Caption = #21512#35745#37329#39069' 0.00 '#20803
      Font.Charset = GB2312_CHARSET
      Font.Color = 3815994
      Font.Height = -15
      Font.Name = #24494#36719#38597#40657
      Font.Style = [fsBold]
      ParentFont = False
    end
    object lblStatus: TLabel
      Left = 330
      Top = 25
      Width = 250
      Height = 17
      AutoSize = False
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
      Layout = tlCenter
    end
    object btnPost: TButton
      Left = 592
      Top = 14
      Width = 110
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #20445#23384#24182#36807#36134
      TabOrder = 0
      OnClick = btnPostClick
    end    object btnSave: TButton
      Left = 710
      Top = 14
      Width = 100
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #23384#20026#33609#31295
      TabOrder = 1
      OnClick = btnSaveClick
    end
    object btnClose: TButton
      Left = 818
      Top = 14
      Width = 100
      Height = 32
      Anchors = [akTop, akRight]
      Caption = #20851#38381
      TabOrder = 2
      OnClick = btnCloseClick
    end
  end
  object pnlAdd: TPanel
    Left = 0
    Top = 488
    Width = 940
    Height = 74
    Align = alBottom
    BevelOuter = bvNone
    Color = 15790320
    ParentBackground = False
    ParentColor = False
    TabOrder = 3
    object lblItem: TLabel
      Left = 18
      Top = 8
      Width = 60
      Height = 17
      Caption = #21830#21697
    end
    object lblQty: TLabel
      Left = 330
      Top = 8
      Width = 60
      Height = 17
      Caption = #25968#37327
    end
    object lblPrice: TLabel
      Left = 410
      Top = 8
      Width = 60
      Height = 17
      Caption = #21333#20215
    end
    object lblHint: TLabel
      Left = 18
      Top = 50
      Width = 700
      Height = 17
      Caption = #25552#31034
      Font.Charset = GB2312_CHARSET
      Font.Color = 6316128
      Font.Height = -12
      Font.Name = #24494#36719#38597#40657
      Font.Style = []
      ParentFont = False
    end
    object cbItem: TComboBox
      Left = 18
      Top = 26
      Width = 300
      Height = 25
      Style = csDropDownList
      TabOrder = 0
      OnChange = cbItemChange
    end
    object edQty: TEdit
      Left = 330
      Top = 26
      Width = 70
      Height = 25
      TabOrder = 1
      Text = '1'
    end
    object edPrice: TEdit
      Left = 410
      Top = 26
      Width = 80
      Height = 25
      TabOrder = 2
      Text = '0.00'
    end
    object btnAddLine: TButton
      Left = 504
      Top = 24
      Width = 92
      Height = 28
      Caption = #28155#21152#34892
      TabOrder = 3
      OnClick = btnAddLineClick
    end
    object btnDelLine: TButton
      Left = 604
      Top = 24
      Width = 92
      Height = 28
      Caption = #21024#38500#34892
      TabOrder = 4
      OnClick = btnDelLineClick
    end
  end
  object pnlGrid: TPanel
    Left = 0
    Top = 148
    Width = 940
    Height = 340
    Align = alClient
    BevelOuter = bvNone
    TabOrder = 4
    object sgLines: TStringGrid
      Left = 0
      Top = 0
      Width = 940
      Height = 340
      Align = alClient
      ColCount = 7
      DefaultRowHeight = 24
      FixedCols = 0
      RowCount = 2
      Options = [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRangeSelect, goColSizing, goRowSelect]
      TabOrder = 0
      OnDblClick = sgLinesDblClick
      ColWidths = (
        60
        110
        240
        70
        90
        90
        120)
    end
  end
end
